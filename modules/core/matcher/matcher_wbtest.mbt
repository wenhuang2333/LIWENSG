///|
fn has_sentinel(text : String, literal : String) -> Bool {
  text.contains(literal)
}

///|
test "escaper: single and variadic metavariables" {
  let spec = @cst.LexSpec::typescript()
  let out = escape_pattern(spec, "f($X, $$$REST)", '$')
  assert_true(has_sentinel(out.text, "__LIWENSG_MV1_S_X__"))
  assert_true(has_sentinel(out.text, "__LIWENSG_MV1_M_REST__"))
  assert_eq(out.salt, 1)
}

///|
test "escaper: JS template interpolation only in ${...}" {
  let spec = @cst.LexSpec::typescript()
  let out = escape_pattern(spec, "`hi ${$USER}`", '$')
  assert_true(has_sentinel(out.text, "__LIWENSG_MV1_S_USER__"))
  // `$` in template text is not a metavariable.
  let out2 = escape_pattern(spec, "`hi $USER`", '$')
  assert_true(out2.text.contains("$USER"))
  let out3 = escape_pattern(spec, "`${$A + $B}`", '$')
  assert_true(has_sentinel(out3.text, "__LIWENSG_MV1_S_A__"))
  assert_true(has_sentinel(out3.text, "__LIWENSG_MV1_S_B__"))
}

///|
test "escaper: guard against identifier prefix and JS placeholder" {
  let spec = @cst.LexSpec::typescript()
  assert_true(escape_pattern(spec, "foo$BAR", '$').text.contains("$BAR"))
  assert_true(escape_pattern(spec, "${x}", '$').text.contains("${x}"))
}

///|
test "escaper: strings and comments are transparent" {
  let rust = @cst.LexSpec::rust()
  assert_true(escape_pattern(rust, "println!(\"$X\")", '$').text.contains("$X"))
  assert_true(escape_pattern(rust, "r#\"$X\"#", '$').text.contains("$X"))
  assert_true(
    escape_pattern(rust, "/* /* $X */ */ $Y", '$').text.contains("/* $X */"),
  )
  assert_true(
    has_sentinel(
      escape_pattern(rust, "/* /* $X */ */ $Y", '$').text,
      "__LIWENSG_MV1_S_Y__",
    ),
  )
  let py = @cst.LexSpec::python()
  assert_true(escape_pattern(py, "\"\"\"$X\"\"\"", '$').text.contains("$X"))
  assert_true(escape_pattern(py, "# $X", '$').text.contains("$X"))
  let mb = @cst.LexSpec::moonbit()
  assert_true(escape_pattern(mb, "#| $X", '$').text.contains("$X"))
}

///|
test "escaper: custom expando char" {
  let spec = @cst.LexSpec::rust()
  let out = escape_pattern(spec, "@VAR + $X", '@')
  assert_true(has_sentinel(out.text, "__LIWENSG_MV1_S_VAR__"))
  assert_true(out.text.contains("$X"))
}

///|
test "escaper: adaptive salt avoids collisions" {
  let spec = @cst.LexSpec::typescript()
  let out = escape_pattern(spec, "__LIWENSG_MV1_S_Q__ $X", '$')
  assert_eq(out.salt, 2)
  assert_true(has_sentinel(out.text, "__LIWENSG_MV2_S_X__"))
}

///|
test "sentinel decoding round-trips every form" {
  match decode_sentinel("__LIWENSG_MV1_S_FOO__") {
    Some(Single(name)) => assert_eq(name, "FOO")
    _ => abort("expected single")
  }
  match decode_sentinel("__LIWENSG_MV3_A_7__") {
    Some(AnonSingle(seq)) => assert_eq(seq, "7")
    _ => abort("expected anon single")
  }
  match decode_sentinel("__LIWENSG_MV2_M_ARGS__") {
    Some(Multi(name)) => assert_eq(name, "ARGS")
    _ => abort("expected multi")
  }
  match decode_sentinel("__LIWENSG_MV9_AM_12__") {
    Some(AnonMulti(seq)) => assert_eq(seq, "12")
    _ => abort("expected anon multi")
  }
  assert_eq(decode_sentinel("ordinary"), None)
}

///|
test "MetaEnv checkpoint and rollback restore previous values" {
  let env = MetaEnv::new()
  let cp0 = env.checkpoint()
  env.bind("A", Single(1))
  let cp1 = env.checkpoint()
  env.bind("B", Single(2))
  env.bind("A", Single(3))
  assert_eq(env.lookup("A"), Some(Single(3)))
  env.rollback(cp1)
  assert_eq(env.lookup("A"), Some(Single(1)))
  assert_eq(env.lookup("B"), None)
  env.rollback(cp0)
  assert_eq(env.lookup("A"), None)
  assert_true(env.epoch() > 0U)
}

///|
test "structural_eq ignores trivia and rejects text changes" {
  let t = mock_tree(
    "(root (call (identifier a) (comment hello)) (call (identifier a) (comment a much longer note)) (call (identifier b)))",
  )
  let calls = t.nodes_of_kind_name("call")
  assert_eq(calls.length(), 3)
  assert_true(structural_eq(t, calls[0], calls[1]))
  assert_true(!structural_eq(t, calls[0], calls[2]))
}

///|
test "pattern matching binds single metavariables" {
  let rule = compile_mock(
    @rule.RuleNode::pattern("(call (identifier f) (arguments $X))"),
  )
  let tree = mock_tree("(call (identifier f) (arguments (number 1)))")
  let matches = match_all_rules(tree, [rule])
  assert_eq(matches.length(), 1)
  match matches[0].capture("X") {
    Some(Single(id)) => assert_eq(tree.kind_name(id), "number")
    _ => abort("expected X capture")
  }
}

///|
test "repeated metavariables unify structurally" {
  let rule = compile_mock(@rule.RuleNode::pattern("(equal $X $X)"))
  let ok = mock_tree("(equal (identifier a) (identifier a))")
  let bad = mock_tree("(equal (identifier a) (identifier b))")
  assert_eq(match_all_rules(ok, [rule]).length(), 1)
  assert_eq(match_all_rules(bad, [rule]).length(), 0)
}

///|
test "variadic metavariables capture zero to many list items" {
  let rule = compile_mock(
    @rule.RuleNode::pattern("(call (identifier f) (arguments $$$ARGS))"),
  )
  let zero = mock_tree("(call (identifier f) (arguments))")
  let three = mock_tree(
    "(call (identifier f) (arguments (number 1) (number 2) (number 3)))",
  )
  let m0 = match_all_rules(zero, [rule])
  assert_eq(m0.length(), 1)
  match m0[0].capture("ARGS") {
    Some(Multi(nodes~, span~, ..)) => {
      assert_eq(nodes.length(), 0)
      assert_eq(span, None)
    }
    _ => abort("expected multi capture")
  }
  let m3 = match_all_rules(three, [rule])
  assert_eq(m3.length(), 1)
  match m3[0].capture("ARGS") {
    Some(Multi(nodes~, span~, ..)) => {
      assert_eq(nodes.length(), 3)
      assert_true(span is Some(_))
    }
    _ => abort("expected multi capture")
  }
}

///|
const BOMB_BUDGET_MS : UInt64 = 500

///|
test "memoized unifier defuses the 50-argument backtracking bomb" {
  let rule = compile_mock(
    @rule.RuleNode::pattern(
      "(call (identifier f) (arguments $$$A $$$B $$$C $$$D (number 999)))",
    ),
  )
  let mut text = "(call (identifier f) (arguments"
  for i = 0; i < 50; i = i + 1 {
    text = text + " (number " + i.to_string() + ")"
  }
  text = text + "))"
  let tree = mock_tree(text)
  let start = @env.now()
  let matches = match_all_rules(tree, [rule])
  let elapsed = @env.now() - start
  assert_eq(matches.length(), 0)
  assert_true(elapsed < BOMB_BUDGET_MS)
  // Deterministic algorithmic proof (independent of debug CI VM speed):
  // unmemoized 4-variadic split on 50 args takes C(54,4) = 316,251 steps;
  // memoization finishes well below 5,000 steps without tripping budget.
  let call_node = tree.nodes_of_kind_name("call")[0]
  let env = MetaEnv::new()
  let budget = MatchBudget::new(steps=20_000)
  let matched = match_node(
    rule.patterns()[0],
    tree,
    call_node,
    rule.patterns()[0].root(),
    env,
    budget,
  )
  assert_false(matched)
  assert_false(budget.exceeded)
  let steps_used = 20_000 - budget.steps_left
  assert_true(steps_used < 5_000)
}

///|
test "strictness: Cst sees trivia, Smart skips it" {
  let with_comment = @rule.RuleNode::pattern(
    "(call (identifier f) (comment hi) (arguments))",
  )
  let target = mock_tree("(call (identifier f) (arguments))")
  let smart = compile_mock(with_comment)
  assert_eq(match_all_rules(target, [smart]).length(), 1)
  let cst_rule = @rule.RuleNode::Pattern({
    code: "(call (identifier f) (comment hi) (arguments))",
    context: None,
    selector: None,
    strictness: @rule.MatchStrictness::Cst,
    expando_char: None,
  })
  let cst = compile_mock(cst_rule)
  assert_eq(match_all_rules(target, [cst]).length(), 0)
}

///|
test "strictness: Smart honors explicit punctuation, Ast ignores it" {
  let code = "(expr _plus (identifier a) (identifier b))"
  let target = mock_tree("(expr _star (identifier a) (identifier b))")
  let smart = compile_mock(
    @rule.RuleNode::Pattern({
      code,
      context: None,
      selector: None,
      strictness: @rule.MatchStrictness::Smart,
      expando_char: None,
    }),
  )
  assert_eq(match_all_rules(target, [smart]).length(), 0)
  let ast = compile_mock(
    @rule.RuleNode::Pattern({
      code,
      context: None,
      selector: None,
      strictness: @rule.MatchStrictness::Ast,
      expando_char: None,
    }),
  )
  assert_eq(match_all_rules(target, [ast]).length(), 1)
}

///|
test "strictness: Smart skips redundant target anonymous tokens" {
  let rule = compile_mock(
    @rule.RuleNode::pattern("(expr (identifier a) (identifier b))"),
  )
  let target = mock_tree("(expr _star (identifier a) (identifier b))")
  assert_eq(match_all_rules(target, [rule]).length(), 1)
}

///|
test "strictness: Relaxed unwraps transparent shells" {
  let code = "(expr (group_expr $X) (identifier b))"
  let target = mock_tree("(expr (identifier a) (identifier b))")
  let relaxed = compile_mock(
    @rule.RuleNode::Pattern({
      code,
      context: None,
      selector: None,
      strictness: @rule.MatchStrictness::Relaxed,
      expando_char: None,
    }),
  )
  assert_eq(match_all_rules(target, [relaxed]).length(), 1)
}

///|
test "strictness: Signature ignores leaf text" {
  let code = "(identifier f)"
  let target = mock_tree("(identifier g)")
  let sig = compile_mock(
    @rule.RuleNode::Pattern({
      code,
      context: None,
      selector: None,
      strictness: @rule.MatchStrictness::Signature,
      expando_char: None,
    }),
  )
  assert_eq(match_all_rules(target, [sig]).length(), 1)
  let smart = compile_mock(@rule.RuleNode::pattern(code))
  assert_eq(match_all_rules(target, [smart]).length(), 0)
}

///|
fn inside_rule(stop_by : @rule.StopBy, field : String?) -> @rule.RuleNode {
  @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Inside({
      rule: @rule.RuleNode::Kind("call"),
      stop_by,
      field,
    }),
  ])
}

///|
test "inside: neighbor, end and field constraints" {
  let tree = mock_tree("(fn (body:body (call (identifier:x))))")
  assert_eq(
    match_nodes(tree, compile_mock(inside_rule(@rule.Neighbor, None))).length(),
    1,
  )
  assert_eq(
    match_nodes(tree, compile_mock(inside_rule(@rule.End, None))).length(),
    1,
  )
  assert_eq(
    match_nodes(tree, compile_mock(inside_rule(@rule.Neighbor, Some("x")))).length(),
    1,
  )
  assert_eq(
    match_nodes(tree, compile_mock(inside_rule(@rule.Neighbor, Some("other")))).length(),
    0,
  )
}

///|
test "inside: until boundary stops the walk" {
  let tree = mock_tree("(fn (call (identifier x)))")
  let stop = @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Inside({
      rule: @rule.RuleNode::Kind("fn"),
      stop_by: @rule.Until(@rule.RuleNode::Kind("call")),
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(stop)).length(), 0)
  let through = @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Inside({
      rule: @rule.RuleNode::Kind("fn"),
      stop_by: @rule.End,
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(through)).length(), 1)
}

///|
test "has: neighbor, end, bloom pruning and until" {
  let tree = mock_tree("(block (call (identifier x)))")
  let neighbor = @rule.RuleNode::All([
    @rule.RuleNode::Kind("block"),
    @rule.RuleNode::Has({
      rule: @rule.RuleNode::Kind("call"),
      stop_by: @rule.Neighbor,
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(neighbor)).length(), 1)
  let deep_neighbor = @rule.RuleNode::All([
    @rule.RuleNode::Kind("block"),
    @rule.RuleNode::Has({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.Neighbor,
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(deep_neighbor)).length(), 0)
  let deep_end = @rule.RuleNode::All([
    @rule.RuleNode::Kind("block"),
    @rule.RuleNode::Has({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.End,
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(deep_end)).length(), 1)
  let stopped = @rule.RuleNode::All([
    @rule.RuleNode::Kind("block"),
    @rule.RuleNode::Has({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.Until(@rule.RuleNode::Kind("call")),
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(stopped)).length(), 0)
}

///|
test "follows and precedes: neighbor, end, field and until" {
  let tree = mock_tree("(list (identifier a) (identifier b) (identifier c))")
  let follows = @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Follows({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.Neighbor,
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(follows)).length(), 2)
  let precedes = @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Precedes({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.Neighbor,
      field: None,
    }),
  ])
  assert_eq(match_nodes(tree, compile_mock(precedes)).length(), 2)
  let field_tree = mock_tree(
    "(list (identifier:first a) (identifier:second b))",
  )
  let follows_field = @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Follows({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.Neighbor,
      field: Some("first"),
    }),
  ])
  let field_matches = match_nodes(field_tree, compile_mock(follows_field))
  assert_eq(field_matches.length(), 1)
  let stopped_tree = mock_tree("(list (identifier a) (stop) (identifier b))")
  let follows_until = @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Follows({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.Until(@rule.RuleNode::Kind("stop")),
      field: None,
    }),
  ])
  assert_eq(match_nodes(stopped_tree, compile_mock(follows_until)).length(), 0)
  let follows_end = @rule.RuleNode::All([
    @rule.RuleNode::Kind("identifier"),
    @rule.RuleNode::Follows({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.End,
      field: None,
    }),
  ])
  assert_eq(match_nodes(stopped_tree, compile_mock(follows_end)).length(), 1)
}

///|
test "Not never leaks bindings into the outer environment" {
  let rule = compile_mock(
    @rule.RuleNode::All([
      @rule.RuleNode::pattern("(call (identifier $X) (arguments))"),
      @rule.RuleNode::Not(
        @rule.RuleNode::All([
          @rule.RuleNode::pattern("$Y"),
          @rule.RuleNode::Kind("nonexistent"),
        ]),
      ),
    ]),
  )
  let tree = mock_tree("(call (identifier f) (arguments))")
  let matches = match_all_rules(tree, [rule])
  assert_eq(matches.length(), 1)
  assert_true(matches[0].capture("X") is Some(_))
  assert_eq(matches[0].capture("Y"), None)
}

///|
test "utils are evaluated and root-kind planning agrees with brute force" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  utils.set("isNumber", @rule.RuleNode::Kind("number"))
  let cfg = @rule.RuleConfig::new(
    "calls",
    @cst.LangId::Custom("mock"),
    @rule.RuleNode::All([
      @rule.RuleNode::Kind("call"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::Matches("isNumber"),
        stop_by: @rule.End,
        field: None,
      }),
    ]),
  )
  let cfg = { ..cfg, utils, }
  let compiled = compile_rule(MockFrontend::new(), cfg) catch {
    e => abort(Show::to_string(e))
  }
  let tree = mock_tree(
    "(fn (call (identifier f) (arguments (number 1))) (call (identifier g) (arguments)))",
  )
  let indexed = match_all_rules(tree, [compiled])
  let brute = search_bruteforce(tree, [compiled])
  assert_eq(indexed.length(), 1)
  assert_eq(brute.length(), indexed.length())
  assert_eq(brute[0].node, indexed[0].node)
}

///|
test "indexed search and brute force produce identical result sets" {
  let r1 = compile_mock(
    @rule.RuleNode::pattern("(call (identifier f) (arguments))"),
  )
  let r2 = compile_mock(@rule.RuleNode::Kind("identifier"))
  let r3 = compile_mock(
    @rule.RuleNode::All([
      @rule.RuleNode::Kind("number"),
      @rule.RuleNode::Inside({
        rule: @rule.RuleNode::Kind("call"),
        stop_by: @rule.End,
        field: None,
      }),
    ]),
  )
  let tree = mock_tree(
    "(fn (call (identifier f) (arguments (number 1) (number 2))) (call (identifier g) (arguments)))",
  )
  let rules = [r1, r2, r3]
  let indexed = match_all_rules(tree, rules)
  let brute = search_bruteforce(tree, rules)
  let key = fn(m : RuleMatch) -> (String, Int32) { (m.rule_id, m.node) }
  let a : Array[(String, Int32)] = indexed.map(key)
  let b : Array[(String, Int32)] = brute.map(key)
  a.sort()
  b.sort()
  assert_eq(a, b)
}

///|
fn match_keys(matches : Array[RuleMatch]) -> Array[(String, Int32)] {
  let out : Array[(String, Int32)] = matches.map(fn(m) { (m.rule_id, m.node) })
  out.sort()
  out
}

///|
test "scoped matching equals full matching on the affected region" {
  let rule = compile_mock(
    @rule.RuleNode::pattern("(call (identifier f) (arguments $$$ARGS))"),
  )
  let rules = [rule]
  let text = "(fn (call (identifier f) (arguments)) (call (identifier f) (arguments (number 1))))"
  let tree = mock_tree(text)
  let second = text.find("(number 1)")
  let start = match second {
    Some(pos) => pos
    None => abort("bad fixture")
  }
  let dirty = [@cst.ByteSpan::new(start, start + 8)]
  let scoped = match_rules_scoped(tree, rules, dirty)
  let candidates = scoped_candidate_ids(tree, rules, dirty)
  let full = match_all_rules(tree, rules)
  let expected : Array[(String, Int32)] = Array()
  for m in full {
    if candidates.contains(m.node) {
      expected.push((m.rule_id, m.node))
    }
  }
  expected.sort()
  assert_eq(match_keys(scoped), expected)
  assert_true(scoped.length() >= 1)
}

///|
test "scoped matching falls back to a full scan above 45% coverage" {
  let rule = compile_mock(
    @rule.RuleNode::pattern("(call (identifier f) (arguments))"),
  )
  let rules = [rule]
  let text = "(fn (call (identifier f) (arguments)) (call (identifier f) (arguments)))"
  let tree = mock_tree(text)
  let dirty = [@cst.ByteSpan::new(0, text.length())]
  let scoped = match_rules_scoped(tree, rules, dirty)
  assert_eq(match_keys(scoped), match_keys(match_all_rules(tree, rules)))
}

///|
test "root_kind_set is Exact for concrete patterns" {
  let rule = compile_mock(
    @rule.RuleNode::pattern("(call (identifier f) (arguments))"),
  )
  match rule.root_kinds() {
    Exact(names) => assert_eq(names, ["call"])
    Universe => abort("expected exact")
  }
  let universe = compile_mock(@rule.RuleNode::pattern("$X"))
  match universe.root_kinds() {
    Universe => ()
    Exact(_) => abort("expected universe")
  }
  assert_true(!rule.is_unmatchable())
}

///|
test "unmatchable conjunction is flagged statically" {
  let rule = compile_mock(
    @rule.RuleNode::All([
      @rule.RuleNode::Kind("call"),
      @rule.RuleNode::Kind("number"),
    ]),
  )
  assert_true(rule.is_unmatchable())
  let tree = mock_tree("(call (number 1))")
  assert_eq(match_all_rules(tree, [rule]).length(), 0)
}
