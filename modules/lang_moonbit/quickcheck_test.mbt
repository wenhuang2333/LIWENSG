// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// ---------------------------------------------------------------------------
// Formal QuickCheck invariants for the MoonBit frontend.
//
// Every property runs `count=200` generated samples from a fixed reproducible
// seed. The generator derives a fresh `splitmix` stream from the sample value,
// so a failure can always be replayed from the reported seed alone.
//
//   Property 1 — indexed and brute-force search agree exactly.
//   Property 2 — rewrites never emit malformed UTF-8 or an invalid CST.
//   Property 3 — the Tier 1 syntax guard is monotone (errors never increase).
//   Property 4 — the fixpoint always terminates and is idempotent when it
//                converges without rejecting any edit.
// ---------------------------------------------------------------------------

///|
fn qc_pick(rs : @splitmix.RandomState, items : Array[String]) -> String {
  let index = rs
    .next_uint(limit=items.length().reinterpret_as_uint())
    .reinterpret_as_int()
  items[index]
}

///|
fn qc_moonbit_ident(rs : @splitmix.RandomState) -> String {
  qc_pick(rs, [
    "a", "b", "c", "x", "y", "z", "acc", "tmp", "n", "m", "foo", "bar",
  ])
}

///|
fn qc_moonbit_expr(rs : @splitmix.RandomState, depth : Int32) -> String {
  if depth <= 0 {
    return match rs.next_uint(limit=4U) {
      0U => qc_pick(rs, ["1", "2", "3", "42", "0"])
      1U => "true"
      2U => "nil"
      _ => qc_pick(rs, ["\"hi\"", "\"中文\"", "\"🚀\""])
    }
  }
  match rs.next_uint(limit=8U) {
    0U | 1U => qc_moonbit_ident(rs)
    2U => qc_moonbit_expr(rs, 0)
    3U =>
      "(" +
      qc_moonbit_expr(rs, depth - 1) +
      " + " +
      qc_moonbit_expr(rs, depth - 1) +
      ")"
    4U =>
      "f(" +
      qc_moonbit_expr(rs, depth - 1) +
      ", " +
      qc_moonbit_expr(rs, depth - 1) +
      ")"
    5U => "g(" + qc_moonbit_expr(rs, depth - 1) + ")"
    6U => "(" + qc_moonbit_expr(rs, depth - 1) + ")"
    _ =>
      "if " +
      qc_moonbit_expr(rs, depth - 1) +
      " > 0 { " +
      qc_moonbit_ident(rs) +
      " } else { " +
      qc_moonbit_expr(rs, depth - 1) +
      " }"
  }
}

///|
fn qc_moonbit_source(rs : @splitmix.RandomState) -> String {
  let builder = StringBuilder()
  builder.write_string("fn helper(a : Int, b : Int) -> Int {\n  a + b\n}\n\n")
  builder.write_string("fn main {\n")
  let count = rs.next_uint(limit=4U).reinterpret_as_int() + 1
  for i in 0..<count {
    builder.write_string("  let ")
    builder.write_string(qc_moonbit_ident(rs))
    builder.write_string("_")
    builder.write_string(i.to_string())
    builder.write_string(" = ")
    builder.write_string(qc_moonbit_expr(rs, 2))
    builder.write_string("\n")
  }
  let calls = rs.next_uint(limit=3U).reinterpret_as_int()
  for _ in 0..<calls {
    builder.write_string("  g(")
    builder.write_string(qc_moonbit_ident(rs))
    builder.write_string(")\n")
  }
  builder.write_string("}\n")
  builder.to_string()
}

///|
fn qc_source_with_trivia(rs : @splitmix.RandomState) -> Bytes {
  let text = qc_moonbit_source(rs)
  let builder = StringBuilder()
  if rs.next_uint(limit=4U) == 0U {
    builder.write_string("\u{FEFF}")
  }
  let eol = if rs.next_uint(limit=2U) == 0U { "\r\n" } else { "\n" }
  let comment = qc_pick(rs, [
    "// 中文注释", "// 🚀 launch", "// 🦀 crab 🐇 rabbit", "// e\u{301} combining",
  ])
  let lines : Array[StringView] = text.split("\n").collect()
  for i, line in lines {
    builder.write_string(line.to_owned())
    if i + 1 < lines.length() {
      builder.write_string(eol)
    }
    if i == 0 {
      builder.write_string(comment)
      builder.write_string(eol)
    }
  }
  @utf8.encode(builder.to_string())
}

///|
fn qc_moonbit_maybe_broken(rs : @splitmix.RandomState) -> String {
  let text = qc_moonbit_source(rs)
  match rs.next_uint(limit=3U) {
    0U => text
    1U => text + "\nfn broken {\n  let (((\n"
    _ => text.replace(old="}", new="{{")
  }
}

///|
fn qc_stop_by(rs : @splitmix.RandomState) -> @rule.StopBy {
  match rs.next_uint(limit=3U) {
    0U => @rule.StopBy::Neighbor
    1U => @rule.StopBy::End
    _ => @rule.StopBy::Until(qc_rule_atomic(rs))
  }
}

///|
fn qc_field(rs : @splitmix.RandomState) -> String? {
  match rs.next_uint(limit=5U) {
    0U => Some(qc_pick(rs, ["body", "name", "expr", "value", "arguments"]))
    _ => None
  }
}

///|
fn qc_rule_atomic(rs : @splitmix.RandomState) -> @rule.RuleNode {
  match rs.next_uint(limit=6U) {
    0U | 1U =>
      @rule.RuleNode::pattern(
        qc_pick(rs, [
          "$X", "nil", "$A + $B", "f($$$ARGS)", "g($X)", "$X + 1", "let $X = $Y",
          "if $C { $$$B }",
        ]),
      )
    2U | 3U =>
      @rule.RuleNode::kind(
        qc_pick(rs, [
          "identifier", "binary_expr", "call_expr", "constant_expr", "let_stmt",
          "fn_decl", "block_expr", "argument_list", "if_expr",
        ]),
      )
    4U =>
      @rule.RuleNode::Regex(qc_pick(rs, ["^a$", "^foo$", "^[0-9]+$", ".*x.*"]))
    _ => @rule.RuleNode::kind("identifier")
  }
}

///|
fn qc_rule_node(rs : @splitmix.RandomState, depth : Int32) -> @rule.RuleNode {
  if depth <= 0 {
    return qc_rule_atomic(rs)
  }
  match rs.next_uint(limit=9U) {
    0U | 1U | 2U => qc_rule_atomic(rs)
    3U =>
      @rule.RuleNode::Inside({
        rule: qc_rule_node(rs, depth - 1),
        stop_by: qc_stop_by(rs),
        field: qc_field(rs),
      })
    4U =>
      @rule.RuleNode::Has({
        rule: qc_rule_node(rs, depth - 1),
        stop_by: qc_stop_by(rs),
        field: qc_field(rs),
      })
    5U =>
      @rule.RuleNode::All([
        qc_rule_node(rs, depth - 1),
        qc_rule_node(rs, depth - 1),
      ])
    6U =>
      @rule.RuleNode::Any([
        qc_rule_node(rs, depth - 1),
        qc_rule_node(rs, depth - 1),
      ])
    7U => @rule.RuleNode::Not(qc_rule_node(rs, depth - 1))
    _ =>
      @rule.RuleNode::Follows({
        rule: qc_rule_node(rs, depth - 1),
        stop_by: qc_stop_by(rs),
        field: qc_field(rs),
      })
  }
}

///|
fn qc_engine() -> @engine.Engine {
  let engine = @engine.Engine::new()
  engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
  engine
}

///|
fn qc_compile_rules(
  engine : @engine.Engine,
  rs : @splitmix.RandomState,
) -> Array[@matcher.CompiledRule] {
  let rules : Array[@matcher.CompiledRule] = Array()
  let count = rs.next_uint(limit=3U).reinterpret_as_int() + 1
  for i in 0..<count {
    let node = qc_rule_node(rs, 2)
    let cfg = @rule.RuleConfig::new(
      "qc-rule-" + i.to_string(),
      @cst.LangId::MoonBit,
      node,
    )
    let compiled = engine.compile_rule(cfg) catch { _ => continue }
    rules.push(compiled)
  }
  rules
}

///|
fn qc_match_keys(matches : Array[@matcher.RuleMatch]) -> Array[(String, Int32)] {
  let out : Array[(String, Int32)] = Array()
  for m in matches {
    out.push((m.rule_id, m.node))
  }
  out.sort()
  out
}

///|
fn qc_property_indexed_equals_bruteforce(seed : UInt64) -> Bool {
  let engine = qc_engine()
  let rs = @splitmix.RandomState::RandomState(seed~)
  let source = qc_moonbit_source(rs)
  let tree = engine.parse(
    lang=@cst.LangId::MoonBit,
    source=@utf8.encode(source),
  ) catch {
    _ => return true
  }
  let rule_rs = @splitmix.RandomState::RandomState(seed=seed ^ 0xA5A5_A5A5UL)
  let rules = qc_compile_rules(engine, rule_rs)
  if rules.is_empty() {
    return true
  }
  let indexed = qc_match_keys(@matcher.match_all_rules(tree, rules))
  let bruteforce = qc_match_keys(@matcher.search_bruteforce(tree, rules))
  indexed == bruteforce
}

///|
test "quickcheck property 1: indexed search equals brute-force search" {
  @quickcheck.check(
    (seed : UInt64) => qc_property_indexed_equals_bruteforce(seed),
    count=200,
    max_size=100,
    seed=0x5EED_0001UL,
    counterexample_context=fn(seed) { "seed=" + seed.to_string() },
  )
}

///|
fn qc_property_utf8_and_invariants(seed : UInt64) -> Bool {
  let engine = qc_engine()
  let rs = @splitmix.RandomState::RandomState(seed~)
  let bytes = qc_source_with_trivia(rs)
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="$A + $B",
    rewrite="add($A, $B)",
  ) catch {
    _ => return true
  }
  let config : @rewriter.FixpointConfig = {
    ..@rewriter.FixpointConfig::default(),
    max_iterations: 4,
  }
  let outcome = engine.rewrite_bytes(
    lang=@cst.LangId::MoonBit,
    source=bytes,
    rules=[rule],
    config~,
  ) catch {
    _ => return true
  }
  // Strict decoding must never observe a `Malformed` sequence.
  ignore(@utf8.decode(outcome.output_bytes[:]) catch { _ => return false })
  let tree = engine.parse(
    lang=@cst.LangId::MoonBit,
    source=outcome.output_bytes,
  ) catch {
    _ => return false
  }
  @cst.validate_cst_invariants(tree) catch {
    _ => return false
  }
  true
}

///|
test "quickcheck property 2: rewrites stay valid UTF-8 and satisfy CST invariants" {
  @quickcheck.check(
    (seed : UInt64) => qc_property_utf8_and_invariants(seed),
    count=200,
    max_size=100,
    seed=0x5EED_0002UL,
    counterexample_context=fn(seed) { "seed=" + seed.to_string() },
  )
}

///|
fn qc_property_tier1_monotone(seed : UInt64) -> Bool {
  let engine = qc_engine()
  let rs = @splitmix.RandomState::RandomState(seed~)
  let source = qc_moonbit_maybe_broken(rs)
  let bytes = @utf8.encode(source)
  let baseline_tree = engine.parse(lang=@cst.LangId::MoonBit, source=bytes) catch {
    _ => return true
  }
  let pattern = qc_pick(rs, [
    "$A + $B", "nil", "$X", "f($$$ARGS)", "let $X = $Y",
  ])
  let template = qc_pick(rs, [
    "{", "(((", "fn (", "let = ", "][", "0x", "\"unterminated", "=>", "fn", "let x =",
    "🚀🚀", "$X $Y $Z",
  ])
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern~,
    rewrite=template,
  ) catch {
    _ => return true
  }
  let config : @rewriter.FixpointConfig = {
    ..@rewriter.FixpointConfig::default(),
    max_iterations: 4,
    max_bisect_parses: 16,
    enforce_syntax_guard: true,
  }
  let outcome = engine.rewrite_bytes(
    lang=@cst.LangId::MoonBit,
    source=bytes,
    rules=[rule],
    config~,
  ) catch {
    _ => return true
  }
  ignore(baseline_tree)
  outcome.final_errors <= outcome.baseline_errors
}

///|
test "quickcheck property 3: Tier 1 syntax guard never increases errors" {
  @quickcheck.check(
    (seed : UInt64) => qc_property_tier1_monotone(seed),
    count=200,
    max_size=100,
    seed=0x5EED_0003UL,
    counterexample_context=fn(seed) { "seed=" + seed.to_string() },
  )
}

///|
fn qc_property_fixpoint(seed : UInt64) -> Bool {
  let engine = qc_engine()
  let rs = @splitmix.RandomState::RandomState(seed~)
  let source = qc_moonbit_source(rs)
  let bytes = @utf8.encode(source)
  let (pattern, template) = match rs.next_uint(limit=4U) {
    0U => ("$A + $B", "add($A, $B)")
    1U => ("$A + $B", "$B + $A")
    2U => ("nil", "None")
    _ => ("f($$$ARGS)", "f($$$ARGS, 0)")
  }
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern~,
    rewrite=template,
  ) catch {
    _ => return true
  }
  let config : @rewriter.FixpointConfig = {
    ..@rewriter.FixpointConfig::default(),
    max_iterations: rs.next_uint(limit=5U).reinterpret_as_int() + 1,
    max_growth_ratio: 1.5 + rs.next_double() * 2.5,
    enable_incremental: rs.next_uint(limit=2U) == 0U,
    enforce_syntax_guard: true,
  }
  let outcome = engine.rewrite_bytes(
    lang=@cst.LangId::MoonBit,
    source=bytes,
    rules=[rule],
    config~,
  ) catch {
    _ => return true
  }
  // Termination is structurally bounded; assert the bound held.
  if outcome.iterations > config.max_iterations {
    return false
  }
  match outcome.stop_reason {
    @rewriter.FixpointStopReason::Converged =>
      if outcome.rejected_edits.is_empty() {
        let second = engine.rewrite_bytes(
          lang=@cst.LangId::MoonBit,
          source=outcome.output_bytes,
          rules=[rule],
          config~,
        ) catch {
          _ => return false
        }
        second.output_bytes == outcome.output_bytes
      } else {
        true
      }
    _ => true
  }
}

///|
test "quickcheck property 4: fixpoint terminates and is idempotent on convergence" {
  @quickcheck.check(
    (seed : UInt64) => qc_property_fixpoint(seed),
    count=200,
    max_size=100,
    seed=0x5EED_0004UL,
    counterexample_context=fn(seed) { "seed=" + seed.to_string() },
  )
}
