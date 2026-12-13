///|
fn parse_mbt(src : Bytes) -> @cst.CstTree {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  fe.parse_source(src) catch {
    err => abort("parse failed: " + Show::to_string(err))
  }
}

///|
fn[T : @cst.FrontendAdapter] compile_for(
  fe : T,
  id : String,
  node : @rule.RuleNode,
) -> @matcher.CompiledRule {
  let cfg = @rule.RuleConfig::new(id, @cst.FrontendAdapter::lang_id(fe), node)
  @matcher.compile_rule(fe, cfg) catch {
    err => abort("compile failed: " + Show::to_string(err))
  }
}

///|
test "real moonbit: derive attribute with prefix and suffix captures" {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let tree = parse_mbt(
    b"#derive(Debug, Show)\nstruct Point {\n  x : Int\n  y : Int\n}\n\n#derive(Eq, Show)\nstruct Pair {\n  a : Int\n  b : Int\n}\n",
  )
  let rule = compile_for(
    fe,
    "derive-show",
    @rule.RuleNode::pattern("#derive($$$PRE, Show, $$$POST)"),
  )
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 2)
  match matches[0].capture("PRE") {
    Some(cap) => {
      assert_true(cap.is_multi())
      assert_eq(cap.raw_text(), Some("Debug"))
    }
    None => abort("expected PRE capture")
  }
  match matches[1].capture("PRE") {
    Some(cap) => assert_eq(cap.raw_text(), Some("Eq"))
    None => abort("expected PRE capture")
  }
  match matches[0].capture("POST") {
    Some(cap) => assert_true(cap.is_empty_multi())
    None => abort("expected POST capture")
  }
}

///|
test "real moonbit: method call arguments via block wrapper" {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let src = b"fn main {\n  arr.sub(1, 2, 3)\n  other.call(9)\n}\n"
  let tree = parse_mbt(src)
  let rule = compile_for(
    fe,
    "sub-call",
    @rule.RuleNode::pattern("arr.sub($$$ARGS)"),
  )
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 1)
  match matches[0].capture("ARGS") {
    Some(cap) => {
      assert_true(cap.is_multi())
      assert_eq(cap.nodes().length(), 3)
    }
    None => abort("expected ARGS capture")
  }
}

///|
test "real moonbit: relational inside rule" {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let src = b"fn main {\n  let x = compute(1)\n}\n\nfn other {\n  compute(2)\n}\n"
  let tree = parse_mbt(src)
  let inner = @rule.RuleNode::pattern("compute($X)")
  let relation = @rule.RuleNode::inside(
    @rule.RuleNode::kind("fn_decl"),
    stop_by=@rule.StopBy::End,
  )
  let cfg = @rule.RuleConfig::new(
    "inside-fn",
    @cst.LangId::MoonBit,
    @rule.RuleNode::all([inner, relation]),
  )
  let rule = @matcher.compile_rule(fe, cfg) catch {
    err => abort("compile failed: " + Show::to_string(err))
  }
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 2)
}

///|
test "real moonbit: scoped matches agree with full scan" {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let src = b"fn main {\n  arr.sub(1, 2, 3)\n  arr.sub(4, 5)\n}\n"
  let tree = parse_mbt(src)
  let rule = compile_for(
    fe,
    "sub-call",
    @rule.RuleNode::pattern("arr.sub($$$ARGS)"),
  )
  let all = @matcher.match_all_rules(tree, [rule])
  assert_eq(all.length(), 2)
  // Dirty region covers only the first call site.
  let dirty = [@cst.ByteSpan::new(11, 27)]
  let scoped = @matcher.match_rules_scoped(tree, [rule], dirty)
  assert_eq(scoped.length(), 1)
  assert_eq(scoped[0].node, all[0].node)
}
