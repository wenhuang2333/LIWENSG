///|
fn resolve_known(spec : @rule.PatternSpec) -> String? {
  if spec.code.has_prefix("mv:") {
    None
  } else {
    Some("call_expression")
  }
}

///|
test "kind and pattern root sets intersect" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  let rule = @rule.RuleNode::All([
    @rule.RuleNode::Kind("call_expression"),
    @rule.RuleNode::Pattern(@rule.PatternSpec::simple("f(a)")),
  ])
  match @rule.analyze_root_kinds(rule, utils, resolve_known) {
    Exact(names) => {
      assert_eq(names.length(), 1)
      assert_eq(names[0], "call_expression")
    }
    Universe => abort("expected exact")
  }
}

///|
test "disjoint kind intersection is statically unmatchable" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  let rule = @rule.RuleNode::All([
    @rule.RuleNode::Kind("call_expression"),
    @rule.RuleNode::Kind("identifier"),
  ])
  assert_true(@rule.analyze_root_kinds(rule, utils, resolve_known).is_empty())
  assert_true(@rule.is_statically_unmatchable(rule, utils, resolve_known))
}

///|
test "Any unions root kinds and metavariable patterns are universe" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  let any = @rule.RuleNode::Any([
    @rule.RuleNode::Kind("a"),
    @rule.RuleNode::Kind("b"),
    @rule.RuleNode::Pattern(@rule.PatternSpec::simple("mv:X")),
  ])
  match @rule.analyze_root_kinds(any, utils, resolve_known) {
    Universe => ()
    Exact(_) => abort("expected universe")
  }
  let any2 = @rule.RuleNode::Any([
    @rule.RuleNode::Kind("a"),
    @rule.RuleNode::Kind("b"),
  ])
  match @rule.analyze_root_kinds(any2, utils, resolve_known) {
    Exact(names) => assert_eq(names, ["a", "b"])
    Universe => abort("expected exact")
  }
}

///|
test "utils are resolved for root kinds" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  utils.set("isCall", @rule.RuleNode::Kind("call_expression"))
  match
    @rule.analyze_root_kinds(
      @rule.RuleNode::Matches("isCall"),
      utils,
      resolve_known,
    ) {
    Exact(names) => assert_eq(names, ["call_expression"])
    Universe => abort("expected exact")
  }
}

///|
test "Has requirements produce a descendant kind set" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  let rule = @rule.RuleNode::All([
    @rule.RuleNode::Kind("block"),
    @rule.RuleNode::Has({
      rule: @rule.RuleNode::Kind("identifier"),
      stop_by: @rule.End,
      field: None,
    }),
  ])
  let req = @rule.required_descendant_kinds(rule, utils, resolve_known)
  assert_eq(req, ["identifier"])
}

///|
test "unbounded Has disables pruning" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  let rule = @rule.RuleNode::Has({
    rule: @rule.RuleNode::Any([
      @rule.RuleNode::Kind("a"),
      @rule.RuleNode::Pattern(@rule.PatternSpec::simple("mv:X")),
    ]),
    stop_by: @rule.End,
    field: None,
  })
  assert_eq(@rule.required_descendant_kinds(rule, utils, resolve_known), [])
}

///|
test "relation footprint captures inside, has and sibling bounds" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  let rule = @rule.RuleNode::All([
    @rule.RuleNode::Inside({
      rule: @rule.RuleNode::Kind("fn_decl"),
      stop_by: @rule.End,
      field: None,
    }),
    @rule.RuleNode::Follows({
      rule: @rule.RuleNode::Kind("x"),
      stop_by: @rule.Until(@rule.RuleNode::Kind("stop")),
      field: None,
    }),
    @rule.RuleNode::Has({
      rule: @rule.RuleNode::Kind("y"),
      stop_by: @rule.Neighbor,
      field: None,
    }),
  ])
  let fp = @rule.relation_footprint(rule, utils)
  assert_true(fp.uses_inside)
  assert_true(fp.uses_has)
  assert_true(fp.uses_sibling)
  assert_true(fp.sibling_unbounded)
}

///|
test "neighbor siblings are bounded" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  let rule = @rule.RuleNode::Precedes({
    rule: @rule.RuleNode::Kind("x"),
    stop_by: @rule.Neighbor,
    field: None,
  })
  let fp = @rule.relation_footprint(rule, utils)
  assert_true(fp.uses_sibling)
  assert_true(!fp.sibling_unbounded)
}

///|
test "bloom mask maps known kinds only" {
  let kind_id_of = fn(name : String) -> Int32? {
    match name {
      "a" => Some(0)
      "b" => Some(1)
      _ => None
    }
  }
  let mask = @rule.subtree_bloom_mask(["a", "b", "missing"], kind_id_of)
  assert_eq(mask, @cst.kind_bloom_bit(0) | @cst.kind_bloom_bit(1))
}
