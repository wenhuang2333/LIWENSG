///|
fn sample_tree() -> @cst.CstTree {
  let src = b"foo(a, /* note */ b)"
  let b = @cst.CstBuilder::new(src, @cst.LangId::TypeScript)
  b.open_node("program", "", 0, 20, @cst.FLAG_NAMED)
  b.open_node("call_expression", "", 0, 20, @cst.FLAG_NAMED)
  b.open_node("identifier", "function", 0, 3, @cst.FLAG_NAMED)
  b.close_node()
  b.open_node("arguments", "arguments", 3, 20, @cst.FLAG_NAMED)
  b.open_node("(", "", 3, 4, 0U)
  b.close_node()
  b.open_node("identifier", "", 4, 5, @cst.FLAG_NAMED)
  b.close_node()
  b.open_node(",", "", 5, 6, 0U)
  b.close_node()
  b.open_node("comment", "", 7, 17, @cst.FLAG_TRIVIA)
  b.close_node()
  b.open_node("identifier", "", 18, 19, @cst.FLAG_NAMED)
  b.close_node()
  b.open_node(")", "", 19, 20, 0U)
  b.close_node()
  b.close_node()
  b.close_node()
  b.close_node()
  b.finish()
}

///|
test "builder fills euler, siblings, bloom and merkle" {
  let tree = sample_tree()
  @cst.validate_cst_invariants(tree)
  assert_eq(tree.node_count(), 10)
  assert_eq(tree.kind_name(0), "program")
  assert_eq(tree.root().first_child_id(), 1)
  assert_eq(tree.kind_name(2), "identifier")
  assert_eq(tree.field_name(2), "function")
  assert_eq(tree.node_text(2), "foo")
  assert_eq(tree.node_text(5), "a")
  // named_index: call_expression=0, arguments=1, identifiers 0,1,2
  assert_eq(tree.node(1).named_index(), 0)
  assert_eq(tree.node(2).named_index(), 0)
  assert_eq(tree.node(3).named_index(), 1)
  assert_eq(tree.node(5).named_sibling_count(), 2)
  assert_eq(tree.node(7).is_trivia(), true)
  assert_eq(tree.node(5).is_leaf(), true)
}

///|
test "children, non-trivia children and ancestors" {
  let tree = sample_tree()
  let kids = tree.children(3)
  assert_eq(kids.length(), 6)
  let eff = tree.non_trivia_children(3)
  assert_eq(eff.length(), 5)
  assert_eq(tree.is_ancestor(3, 8), true)
  assert_eq(tree.is_ancestor(8, 3), false)
  assert_eq(tree.named_descendants(0).length(), 5)
}

///|
test "formatting invariance of the merkle hash" {
  let src1 = b"foo(a, /* note */ b)"
  let b1 = @cst.CstBuilder::new(src1, @cst.LangId::TypeScript)
  b1.open_node("call_expression", "", 0, 20, @cst.FLAG_NAMED)
  b1.open_node("identifier", "", 0, 3, @cst.FLAG_NAMED)
  b1.close_node()
  b1.open_node("arguments", "", 3, 20, @cst.FLAG_NAMED)
  b1.open_node("comment", "", 7, 17, @cst.FLAG_TRIVIA)
  b1.close_node()
  b1.open_node("identifier", "", 18, 19, @cst.FLAG_NAMED)
  b1.close_node()
  b1.close_node()
  b1.close_node()
  let t1 = b1.finish()
  @cst.validate_cst_invariants(t1)
  let src2 = b"foo(a, /* a far longer comment here */ b)"
  let b2 = @cst.CstBuilder::new(src2, @cst.LangId::TypeScript)
  b2.open_node("call_expression", "", 0, 41, @cst.FLAG_NAMED)
  b2.open_node("identifier", "", 0, 3, @cst.FLAG_NAMED)
  b2.close_node()
  b2.open_node("arguments", "", 3, 41, @cst.FLAG_NAMED)
  b2.open_node("comment", "", 7, 38, @cst.FLAG_TRIVIA)
  b2.close_node()
  b2.open_node("identifier", "", 39, 40, @cst.FLAG_NAMED)
  b2.close_node()
  b2.close_node()
  b2.close_node()
  let t2 = b2.finish()
  @cst.validate_cst_invariants(t2)
  assert_eq(t1.root().structural_hash(), t2.root().structural_hash())
}

///|
test "deep nesting 300 levels is stack safe" {
  let src = b"x"
  let b = @cst.CstBuilder::new(src, @cst.LangId::MoonBit)
  for _ in 0..<300 {
    b.open_node("group_expr", "", 0, 1, @cst.FLAG_NAMED)
  }
  b.open_node("identifier", "", 0, 1, @cst.FLAG_NAMED)
  b.close_node()
  for _ in 0..<300 {
    b.close_node()
  }
  let tree = b.finish()
  @cst.validate_cst_invariants(tree)
  assert_eq(tree.node_count(), 301)
  assert_eq(tree.root().subtree_end(), 301)
}

///|
test "error accounting and external diagnostics" {
  let src = b"let = "
  let b = @cst.CstBuilder::new(src, @cst.LangId::MoonBit)
  b.open_node("source_file", "", 0, 6, @cst.FLAG_NAMED)
  b.open_node("ERROR", "", 4, 6, @cst.FLAG_ERROR)
  b.close_node()
  b.open_node("missing", "", 6, 6, @cst.FLAG_MISSING)
  b.close_node()
  b.close_node()
  b.add_external_errors(2)
  let tree = b.finish()
  @cst.validate_cst_invariants(tree)
  assert_eq(tree.error_count(), 4)
}

///|
test "heap, single child and duplicate spans" {
  let src = b"()"
  let b = @cst.CstBuilder::new(src, @cst.LangId::TypeScript)
  b.open_node("parenthesized_expression", "", 0, 2, @cst.FLAG_NAMED)
  b.open_node("(", "", 0, 1, 0U)
  b.close_node()
  b.open_node("identifier", "", 1, 1, @cst.FLAG_NAMED)
  b.close_node()
  b.open_node(")", "", 1, 2, 0U)
  b.close_node()
  b.close_node()
  let tree = b.finish()
  @cst.validate_cst_invariants(tree)
  assert_eq(tree.node_text(2), "")
}

///|
test "dump is readable" {
  let tree = sample_tree()
  let dump = @cst.dump_cst_sexp(tree)
  assert_true(dump.contains("program [0..20)"))
  assert_true(dump.contains("comment"))
  assert_eq(@cst.dump_cst_text(tree), "foo(a, /* note */ b)")
}
