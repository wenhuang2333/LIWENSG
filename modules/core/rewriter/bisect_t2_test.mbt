///|
fn line_of_needle(text : String, needle : String) -> Int32? {
  let chars = text.to_array()
  match text.find(needle) {
    None => None
    Some(index) => {
      let mut line = 1
      let mut i = 0
      while i < index && i < chars.length() {
        if chars[i] == '\n' {
          line = line + 1
        }
        i = i + 1
      }
      Some(line)
    }
  }
}

///|
fn tier2_diag(
  file : String,
  line : Int32,
  code : String,
  message : String,
) -> @tx.SemanticDiagnostic {
  {
    file,
    start_line: line,
    start_col: 1,
    end_line: line,
    end_col: 2,
    severity: @tx.OracleSeverity::Error,
    code: Some(code),
    message,
  }
}

///|
/// Scripted oracle: returns a diagnostic on the line containing `needle`, plus
/// a fixed baseline when no staged files are supplied.
struct ScriptedOracle {
  needle : String
  code : String
  message : String
  baseline : Array[@tx.SemanticDiagnostic]
  far_line : Int32
  mut calls : Int32
}

///|
fn ScriptedOracle::new(
  needle : String,
  code : String,
  message : String,
  baseline : Array[@tx.SemanticDiagnostic],
  far_line : Int32,
) -> ScriptedOracle {
  {
    needle,
    code,
    message,
    baseline,
    far_line,
    calls: 0,
  }
}

///|
impl @tx.SemanticOracle for ScriptedOracle with fn name(_self) {
  "scripted"
}

///|
impl @tx.SemanticOracle for ScriptedOracle with fn check(
  self,
  _root,
  staged,
) {
  self.calls = self.calls + 1
  if staged.is_empty() {
    return self.baseline.copy()
  }
  let out : Array[@tx.SemanticDiagnostic] = Array()
  for path, bytes in staged {
    let text = @utf8.decode_lossy(bytes[:])
    if text.contains(self.needle) {
      let line = if self.far_line > 0 {
        self.far_line
      } else {
        match line_of_needle(text, self.needle) {
          Some(value) => value
          None => 1
        }
      }
      out.push(tier2_diag(path, line, self.code, self.message))
    }
  }
  out
}

///|
fn line_span(line_index : Int32) -> (@cst.ByteSpan, Int32) {
  // Lines are `abcd\n`, so each line is 5 bytes.
  (@cst.ByteSpan::new(line_index * 5, line_index * 5 + 4), line_index + 1)
}

///|
fn simple_patch(
  line : Int32,
  replacement : String,
  rule_id : String,
) -> @rewriter.GlobalPatch {
  let (span, line_no) = line_span(line)
  {
    path: "f.mbt",
    rule_id,
    old_span: span,
    replacement: @utf8.encode(replacement),
    old_start_line: line_no,
    old_end_line: line_no,
    new_start_line: line_no,
    new_end_line: line_no,
    original_snippet: "abcd",
    attempted_snippet: replacement,
  }
}

///|
/// Eleven five-line blocks (`abcd\n` x5). Patches target line 1 of each block,
/// so default proximity (2 lines) keeps them far apart.
fn blocked_file() -> Map[String, Bytes] {
  let buf = StringBuilder()
  for _i = 0; _i < 55; _i = _i + 1 {
    buf.write_string("abcd\n")
  }
  let files : Map[String, Bytes] = Map([])
  files.set("f.mbt", @utf8.encode(buf.to_string()))
  files
}

///|
fn block_patch(
  block : Int,
  replacement : String,
  rule_id : String,
) -> @rewriter.GlobalPatch {
  let start = block * 25
  let line_no = block * 5 + 1
  {
    path: "f.mbt",
    rule_id,
    old_span: @cst.ByteSpan::new(start, start + 4),
    replacement: @utf8.encode(replacement),
    old_start_line: line_no,
    old_end_line: line_no,
    new_start_line: line_no,
    new_end_line: line_no,
    original_snippet: "abcd",
    attempted_snippet: replacement,
  }
}

///|
fn eleven_line_file() -> Map[String, Bytes] {
  let buf = StringBuilder()
  for i = 0; i < 11; i = i + 1 {
    buf.write_string("abcd\n")
  }
  let files : Map[String, Bytes] = Map([])
  files.set("f.mbt", @utf8.encode(buf.to_string()))
  files
}

///|
test "tier2 rejects the single bad patch in three oracle checks" {
  let oracle = ScriptedOracle::new(
    "BAD0",
    "E0004",
    "no method `sub` on type `Int`",
    [],
    0,
  )
  let patches : Array[@rewriter.GlobalPatch] = Array()
  for block = 0; block < 11; block = block + 1 {
    let replacement = if block == 5 { "BAD0" } else { "good" }
    patches.push(block_patch(block, replacement, "r" + block.to_string()))
  }
  let result = @rewriter.run_tier2_type_guard(
    oracle,
    "/ws",
    blocked_file(),
    patches,
    @tx.TypeGuardConfig::default(),
  )
  assert_eq(result.accepted.length(), 10)
  assert_eq(result.rejected.length(), 1)
  assert_eq(result.checks_used, 3)
  assert_true(result.verified)
  assert_false(result.budget_exceeded)
  assert_eq(result.rejected[0].tier, @tx.RejectTier::Tier2Type)
  assert_true(result.rejected[0].reason.contains("E0004"))
  assert_true(result.rejected[0].reason.contains("sub"))
  assert_eq(result.rejected[0].patch.new_start_line, 26)
}

///|
test "tier2 projection does not flag a pre-existing shifted error" {
  let baseline = [
    tier2_diag("f.mbt", 3, "E0001", "type mismatch"),
  ]
  let oracle = ScriptedOracle::new(
    "EXISTING",
    "E0001",
    "type mismatch",
    baseline,
    0,
  )
  let files : Map[String, Bytes] = Map([])
  files.set("f.mbt", @utf8.encode("first\nsecond\nEXISTING\nlast\n"))
  let patch : @rewriter.GlobalPatch = {
    path: "f.mbt",
    rule_id: "grow",
    old_span: @cst.ByteSpan::new(6, 12),
    replacement: @utf8.encode("extra\nnew"),
    old_start_line: 2,
    old_end_line: 2,
    new_start_line: 2,
    new_end_line: 3,
    original_snippet: "second",
    attempted_snippet: "extra\nnew",
  }
  let result = @rewriter.run_tier2_type_guard(
    oracle,
    "/ws",
    files,
    [patch],
    @tx.TypeGuardConfig::default(),
  )
  assert_eq(result.accepted.length(), 1)
  assert_eq(result.rejected.length(), 0)
  assert_true(result.verified)
  assert_eq(result.checks_used, 2)
}

///|
test "tier2 falls back to bisection for indirect diagnostics" {
  let oracle = ScriptedOracle::new(
    "BAD0",
    "E4014",
    "indirect type propagation failure",
    [],
    20,
  )
  let patches = [
    simple_patch(0, "good", "p0"),
    simple_patch(1, "BAD0", "p1"),
    simple_patch(2, "good", "p2"),
  ]
  let result = @rewriter.run_tier2_type_guard(
    oracle,
    "/ws",
    eleven_line_file(),
    patches,
    @tx.TypeGuardConfig::default(),
  )
  assert_eq(result.accepted.length(), 2)
  assert_eq(result.rejected.length(), 1)
  assert_eq(result.rejected[0].patch.rule_id, "p1")
  assert_true(result.rejected[0].reason.contains("E4014"))
  assert_true(result.verified)
  assert_true(result.checks_used >= 4)
  assert_true(result.checks_used <= 8)
}

///|
test "tier2 disabled passes every patch through untouched" {
  let oracle = ScriptedOracle::new("BAD0", "E0004", "boom", [], 0)
  let config = {
    ..@tx.TypeGuardConfig::default(),
    enabled: false,
  }
  let result = @rewriter.run_tier2_type_guard(
    oracle,
    "/ws",
    eleven_line_file(),
    [simple_patch(0, "good", "p0")],
    config,
  )
  assert_eq(result.accepted.length(), 1)
  assert_eq(result.rejected.length(), 0)
  assert_eq(result.checks_used, 0)
  assert_eq(oracle.calls, 0)
}

///|
test "tier2 budget exhaustion rejects pending patches" {
  let oracle = ScriptedOracle::new("BAD0", "E0004", "boom", [], 0)
  let config = {
    ..@tx.TypeGuardConfig::default(),
    max_type_checks: 2,
  }
  let patches = [
    simple_patch(0, "BAD0", "p0"),
    simple_patch(1, "good", "p1"),
  ]
  let result = @rewriter.run_tier2_type_guard(
    oracle,
    "/ws",
    eleven_line_file(),
    patches,
    config,
  )
  assert_true(result.budget_exceeded)
  assert_eq(result.rejected.length(), 2)
  for rejected in result.rejected {
    assert_eq(rejected.tier, @tx.RejectTier::BudgetExceeded)
  }
}
