///|
fn assert_nodes_identical(
  a : @cst.CstTree,
  b : @cst.CstTree,
  offset_a : Int32,
  offset_b : Int32,
  count : Int32,
) -> Unit raise {
  for k = 0; k < count; k = k + 1 {
    let na = a.node(offset_a + k)
    let nb = b.node(offset_b + k)
    assert_eq(na.kind_id(), nb.kind_id())
    assert_eq(na.field_id(), nb.field_id())
    assert_eq(na.start(), nb.start())
    assert_eq(na.end(), nb.end())
    assert_eq(na.flags(), nb.flags())
    assert_eq(na.parent_id(), nb.parent_id())
    assert_eq(na.first_child_id(), nb.first_child_id())
    assert_eq(na.next_sibling_id(), nb.next_sibling_id())
    assert_eq(na.prev_sibling_id(), nb.prev_sibling_id())
    assert_eq(na.subtree_end(), nb.subtree_end())
    assert_eq(na.named_index(), nb.named_index())
    assert_eq(na.named_sibling_count(), nb.named_sibling_count())
    assert_eq(na.subtree_mask(), nb.subtree_mask())
    assert_eq(na.structural_hash(), nb.structural_hash())
  }
}

///|
test "new_with_interns preserves ids and copies a full tree verbatim" {
  let old = sample_tree()
  let b = @cst.CstBuilder::new_with_interns(
    old.source(),
    old.lang(),
    old.kinds_table(),
    old.fields_table(),
  )
  // A brand-new kind must be appended after every preserved id.
  let first_new = b.intern_kind("__brand_new_kind__")
  assert_eq(first_new, old.kind_count())
  // And an existing name must still map to its original id.
  assert_eq(b.intern_kind("arguments"), old.kind_id("arguments").unwrap())
  b.copy_shifted_subtree(old, 0, "", 0)
  let copy = b.finish()
  @cst.validate_cst_invariants(copy)
  assert_eq(copy.node_count(), old.node_count())
  assert_nodes_identical(old, copy, 0, 0, old.node_count())
  assert_eq(copy.root().parent_id(), @cst.NO_NODE)
}

///|
test "copy_shifted_subtree wires a child into an open parent" {
  let old = sample_tree()
  let src = b"wrap(foo(a, /* note */ b))"
  let b = @cst.CstBuilder::new_with_interns(
    src,
    old.lang(),
    old.kinds_table(),
    old.fields_table(),
  )
  b.open_node("wrapper", "", 0, 26, @cst.FLAG_NAMED)
  // Shift the old tree by 5 bytes ("wrap(") and nest it under `wrapper`.
  b.copy_shifted_subtree(old, 0, "body", 5)
  b.open_node(")", "", 25, 26, 0U)
  b.close_node()
  b.close_node()
  let tree = b.finish()
  @cst.validate_cst_invariants(tree)
  assert_eq(tree.node_count(), old.node_count() + 2)
  let wrapper = tree.root()
  assert_eq(tree.kind_name(0), "wrapper")
  assert_eq(wrapper.first_child_id(), 1)
  assert_eq(tree.node(1).parent_id(), 0)
  assert_eq(tree.node(1).prev_sibling_id(), @cst.NO_NODE)
  assert_eq(tree.node(1).next_sibling_id(), old.node_count() + 1)
  assert_eq(tree.field_name(1), "body")
  assert_eq(tree.node(1).start(), old.root().start() + 5)
  assert_eq(tree.node(1).end(), old.root().end() + 5)
  // The wrapper's Merkle hash must fold in the copied child.
  assert_true(wrapper.structural_hash() != 0UL)
}

///|
test "copy_shifted_subtree counts error nodes from the old slice" {
  let src = b"a +"
  let b0 = @cst.CstBuilder::new(src, @cst.LangId::TypeScript)
  b0.open_node("program", "", 0, 3, @cst.FLAG_NAMED)
  b0.open_node("ERROR", "", 0, 3, @cst.FLAG_ERROR)
  b0.open_node("identifier", "", 0, 1, @cst.FLAG_NAMED)
  b0.close_node()
  b0.open_node("missing", "", 3, 3, @cst.FLAG_MISSING)
  b0.close_node()
  b0.close_node()
  b0.close_node()
  let old = b0.finish()
  assert_eq(old.error_count(), 2)
  let b = @cst.CstBuilder::new_with_interns(
    src,
    old.lang(),
    old.kinds_table(),
    old.fields_table(),
  )
  b.copy_shifted_subtree(old, 0, "", 0)
  let copy = b.finish()
  assert_eq(copy.error_count(), 2)
  @cst.validate_cst_invariants(copy)
}
