///|
fn utils_error(
  utils : Map[String, @rule.RuleNode],
  root : @rule.RuleNode,
) -> @rule.RuleError {
  let mut caught : @rule.RuleError? = None
  let _ = @rule.validate_utils(utils, root) catch { e => caught = Some(e) }
  match caught {
    Some(e) => e
    None => abort("expected a utils validation error")
  }
}

///|
fn transform_error(
  transform : Map[String, @rule.TransformOp],
) -> @rule.RuleError {
  let mut caught : @rule.RuleError? = None
  let _ = @rule.validate_transforms(transform) catch { e => caught = Some(e) }
  match caught {
    Some(e) => e
    None => abort("expected a transform validation error")
  }
}

///|
test "unknown util references are rejected" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  utils.set("a", @rule.RuleNode::Kind("call"))
  match utils_error(utils, @rule.RuleNode::Matches("missing")) {
    UnknownUtilRule(name) => assert_eq(name, "missing")
    other => abort("unexpected: " + Show::to_string(other))
  }
}

///|
test "cycles in utils are detected with a path" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  utils.set("a", @rule.RuleNode::Matches("b"))
  utils.set("b", @rule.RuleNode::Matches("c"))
  utils.set("c", @rule.RuleNode::Matches("a"))
  match utils_error(utils, @rule.RuleNode::Matches("a")) {
    CyclicUtilDependency(path) => {
      assert_true(path.length() >= 4)
      assert_eq(path[0], "a")
      assert_eq(path[path.length() - 1], "a")
    }
    other => abort("unexpected: " + Show::to_string(other))
  }
}

///|
test "acyclic diamond utils validate" {
  let utils : Map[String, @rule.RuleNode] = Map([])
  utils.set("leaf", @rule.RuleNode::Kind("identifier"))
  utils.set("left", @rule.RuleNode::Matches("leaf"))
  utils.set("right", @rule.RuleNode::Matches("leaf"))
  utils.set(
    "root",
    @rule.RuleNode::All([
      @rule.RuleNode::Matches("left"),
      @rule.RuleNode::Matches("right"),
    ]),
  )
  @rule.validate_utils(utils, @rule.RuleNode::Matches("root"))
}

///|
test "transform dependency cycles are rejected" {
  let transform : Map[String, @rule.TransformOp] = Map([])
  transform.set(
    "A",
    @rule.TransformOp::Substring(source="$B", start_char=None, end_char=None),
  )
  transform.set(
    "B",
    @rule.TransformOp::Replace(
      source="$A",
      regex="x",
      by="y",
      replace_all=false,
    ),
  )
  match transform_error(transform) {
    InvalidRuleSchema(detail) => assert_true(detail.contains("cyclic"))
    other => abort("unexpected: " + Show::to_string(other))
  }
}

///|
test "transform chains without cycles validate" {
  let transform : Map[String, @rule.TransformOp] = Map([])
  transform.set(
    "A",
    @rule.TransformOp::Substring(source="$B", start_char=None, end_char=None),
  )
  transform.set(
    "B",
    @rule.TransformOp::Replace(
      source="$CAP",
      regex="x",
      by="y",
      replace_all=true,
    ),
  )
  @rule.validate_transforms(transform)
}

///|
test "All positive-first stable bucketing" {
  let rule = @rule.RuleNode::All([
    @rule.RuleNode::Not(@rule.RuleNode::Kind("x")),
    @rule.RuleNode::Inside({
      rule: @rule.RuleNode::Kind("y"),
      stop_by: @rule.Neighbor,
      field: None,
    }),
    @rule.RuleNode::Regex("z"),
    @rule.RuleNode::Pattern(@rule.PatternSpec::simple("p")),
    @rule.RuleNode::Kind("k"),
  ])
  match @rule.reorder_rule(rule) {
    All(nodes) => {
      assert_eq(nodes.length(), 5)
      assert_true(nodes[0] is Kind(_))
      assert_true(nodes[1] is Pattern(_))
      assert_true(nodes[2] is Regex(_))
      assert_true(nodes[3] is Inside(_))
      assert_true(nodes[4] is Not(_))
    }
    _ => abort("expected All")
  }
}

///|
test "bucketing is stable inside each bucket" {
  let rule = @rule.RuleNode::All([
    @rule.RuleNode::Pattern(@rule.PatternSpec::simple("first")),
    @rule.RuleNode::Kind("k"),
    @rule.RuleNode::Pattern(@rule.PatternSpec::simple("second")),
  ])
  match @rule.reorder_rule(rule) {
    All(nodes) =>
      match (nodes[0], nodes[1], nodes[2]) {
        (Kind(_), Pattern(a), Pattern(b)) => {
          assert_eq(a.code, "first")
          assert_eq(b.code, "second")
        }
        _ => abort("unexpected order")
      }
    _ => abort("expected All")
  }
}

///|
test "validate_rule normalizes relations recursively" {
  let cfg = @rule.RuleConfig::new(
    "r",
    @cst.LangId::TypeScript,
    @rule.RuleNode::All([
      @rule.RuleNode::Not(@rule.RuleNode::Kind("x")),
      @rule.RuleNode::Kind("call_expression"),
    ]),
  )
  let normalized = @rule.validate_rule(cfg) catch {
    e => abort("validation failed: " + Show::to_string(e))
  }
  match normalized.rule {
    All(nodes) => {
      assert_true(nodes[0] is Kind(_))
      assert_true(nodes[1] is Not(_))
    }
    _ => abort("expected All")
  }
}
