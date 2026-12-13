///|
fn moonbit_engine() -> @engine.Engine {
  let engine = @engine.Engine::new()
  engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
  engine
}

///|
fn compile_add_rule(engine : @engine.Engine) -> @matcher.CompiledRule {
  engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="$A + $B",
    rewrite="add($A, $B)",
  ) catch {
    e => abort("compile failed: " + Show::to_string(e))
  }
}

///|
fn rewrite_text(
  engine : @engine.Engine,
  rule : @matcher.CompiledRule,
  source : String,
  config? : @rewriter.FixpointConfig,
) -> @rewriter.RewriteOutcome {
  engine.rewrite_bytes(
    lang=@cst.LangId::MoonBit,
    source=@utf8.encode(source),
    rules=[rule],
    config?,
  ) catch {
    e => abort("rewrite failed: " + Show::to_string(e))
  }
}

///|
test "flat left-associative addition converges in one iteration" {
  let engine = moonbit_engine()
  let rule = compile_add_rule(engine)
  let outcome = rewrite_text(
    engine,
    rule,
    "fn f(a, b, c, d) { a + b + c + d }\n",
  )
  assert_eq(outcome.iterations, 1)
  assert_eq(
    @utf8.decode_lossy(outcome.output_bytes),
    "fn f(a, b, c, d) { add(add(add(a, b), c), d) }\n",
  )
}

///|
test "five-level parenthesised addition converges in one iteration" {
  let engine = moonbit_engine()
  let rule = compile_add_rule(engine)
  let outcome = rewrite_text(
    engine,
    rule,
    "fn f(a, b, c, d, e) {\n  let x = ((((a + b) + c) + d) + e)\n}\n",
  )
  assert_eq(outcome.iterations, 1)
  let output = @utf8.decode_lossy(outcome.output_bytes)
  assert_true(output.contains("add(add(add(add(a, b), c), d), e)"))
}

///|
test "empty multi capture at end cleans its separator" {
  let engine = moonbit_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="other(1)",
    rewrite="f(1, $$$REST)",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let outcome = rewrite_text(engine, rule, "fn main {\n  other(1)\n}\n")
  assert_true(@utf8.decode_lossy(outcome.output_bytes).contains("f(1)"))
}

///|
test "empty multi capture at front cleans its separator" {
  let engine = moonbit_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="other(1)",
    rewrite="f($$$PRE, 1)",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let outcome = rewrite_text(engine, rule, "fn main {\n  other(1)\n}\n")
  assert_true(@utf8.decode_lossy(outcome.output_bytes).contains("f(1)"))
}

///|
test "two empty multi captures collapse to an empty call" {
  let engine = moonbit_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="other(1)",
    rewrite="f($$$A, $$$B)",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let outcome = rewrite_text(engine, rule, "fn main {\n  other(1)\n}\n")
  assert_true(@utf8.decode_lossy(outcome.output_bytes).contains("f()"))
}

///|
test "empty multi captures around a literal clean both sides" {
  let engine = moonbit_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="other(1)",
    rewrite="f($$$A, 1, $$$B)",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let outcome = rewrite_text(engine, rule, "fn main {\n  other(1)\n}\n")
  assert_true(@utf8.decode_lossy(outcome.output_bytes).contains("f(1)"))
}

///|
test "BOM CRLF and indentation are preserved across rewrites" {
  let engine = moonbit_engine()
  let rule = compile_add_rule(engine)
  let source = "\u{FEFF}fn f(a, b, c) {\r\n  let x = a + b + c\r\n}\r\n"
  let outcome = rewrite_text(engine, rule, source)
  let output = @utf8.decode_lossy(outcome.output_bytes)
  assert_true(output.has_prefix("\u{FEFF}"))
  assert_true(output.contains("add(add(a, b), c)"))
  assert_true(output.contains("\r\n"))
  let chars = output.to_array()
  let mut i = 0
  let mut lone_lf = false
  while i < chars.length() {
    if chars[i] == '\n' && (i == 0 || chars[i - 1] != '\r') {
      lone_lf = true
    }
    i = i + 1
  }
  assert_false(lone_lf)
}

///|
test "nested negation is stripped in one round" {
  let engine = moonbit_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="!$X",
    rewrite="$X",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let outcome = rewrite_text(
    engine,
    rule,
    "fn f(b : Bool) {\n  let y = !!!!b\n}\n",
  )
  let output = @utf8.decode_lossy(outcome.output_bytes)
  assert_true(output.contains("let y = b"))
}

///|
test "swapping operands trips cycle detection" {
  let engine = moonbit_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="$A + $B",
    rewrite="$B + $A",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let outcome = rewrite_text(
    engine,
    rule,
    "fn f() {\n  let y = a + b\n}\n",
  )
  match outcome.stop_reason {
    @rewriter.CycleDetected(..) => ()
    other => abort("expected cycle, got " + Show::to_string(other))
  }
}

///|
test "call wrapping trips the growth guard" {
  let engine = moonbit_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="g($X)",
    rewrite="g(($X, $X))",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let config = {
    ..@rewriter.FixpointConfig::default(),
    max_growth_ratio: 1.0,
    min_growth_slack: 0,
  }
  let outcome = rewrite_text(
    engine,
    rule,
    "fn f() {\n  let y = g(x)\n}\n",
    config=config,
  )
  match outcome.stop_reason {
    @rewriter.GrowthLimitExceeded(..) => ()
    other => abort("expected growth limit, got " + Show::to_string(other))
  }
}

///|
test "engine detects language and reports incremental support" {
  let engine = moonbit_engine()
  assert_true(engine.has_language(@cst.LangId::MoonBit))
  assert_false(engine.has_language(@cst.LangId::TypeScript))
  assert_eq(engine.detect_language("src/main.mbt"), Some(@cst.LangId::MoonBit))
  assert_eq(engine.detect_language("src/main.unknown"), None)
  // The MoonBit frontend is pure and has no incremental session.
  assert_false(engine.supports_incremental(@cst.LangId::MoonBit))
}

///|
test "engine verify_rule separates valid and invalid cases" {
  let engine = moonbit_engine()
  let cfg = @rule.RuleConfig::new(
    "show-derive",
    @cst.LangId::MoonBit,
    @rule.RuleNode::pattern("#derive($$$PRE, Show, $$$POST)"),
  )
  let report = engine.verify_rule(
    cfg,
    valid_cases=["#derive(Show)\nstruct A {\n  x : Int\n}\n"],
    invalid_cases=[("#derive(Eq)\nstruct B {\n  x : Int\n}\n", None)],
  ) catch {
    e => abort(Show::to_string(e))
  }
  assert_true(report.passed)
  assert_eq(report.failures.length(), 0)
}

///|
test "preview_transaction stages bytes and certifies exact rollback" {
  let engine = moonbit_engine()
  let rule = compile_add_rule(engine)
  let source = "fn f(a, b, c) {\n  let x = a + b + c\n}\n"
  let prepared = engine.preview_transaction(
    workspace_root="/ws",
    files=[(@cst.LangId::MoonBit, "src/main.mbt", @utf8.encode(source))],
    rules=[rule],
  ) catch {
    e => abort("preview failed: " + Show::to_string(e))
  }
  let staged = prepared.staged_bytes()
  let staged_bytes = match staged.get("src/main.mbt") {
    Some(value) => value
    None => abort("missing staged file")
  }
  assert_true(
    @utf8.decode_lossy(staged_bytes).contains("add(add(a, b), c)"),
  )
  let cert = prepared.certificate
  assert_eq(cert.schema_version, @tx.CERT_SCHEMA_VERSION)
  assert_eq(cert.engine_version, @tx.ENGINE_VERSION)
  assert_eq(cert.entries.length(), 1)
  let entry = cert.entries[0]
  assert_eq(entry.path, "src/main.mbt")
  assert_eq(entry.before_hash.length(), 16)
  assert_eq(entry.after_hash.length(), 16)
  assert_eq(entry.baseline_syntax_errors, 0)
  assert_eq(entry.final_syntax_errors, 0)
  assert_true(entry.iterations >= 1)
  let restored = @tx.apply_reverse_hunks(staged_bytes, entry.reverse_hunks) catch {
    e => abort("reverse failed: " + Show::to_string(e))
  }
  assert_true(restored == @utf8.encode(source))
  let parsed = @tx.parse_certificate_json(
    @tx.PatchCertificate::to_json_string(cert),
  ) catch {
    e => abort("cert parse failed: " + Show::to_string(e))
  }
  assert_eq(parsed.entries.length(), 1)
  assert_eq(parsed.entries[0].before_hash, entry.before_hash)
  assert_eq(
    prepared.expected_hashes().get("src/main.mbt"),
    Some(entry.before_hash),
  )
}
