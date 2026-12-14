///|
/// A small valid tree: `program(a, b)` over the ASCII source `"xyz"`.
fn cov_validate_base() -> CstTree {
  let b = CstBuilder::new(b"xyz", LangId::Json)
  b.open_node("program", "", 0, 3, FLAG_NAMED)
  b.open_node("a", "", 0, 1, FLAG_NAMED)
  b.close_node()
  b.open_node("b", "", 2, 3, FLAG_NAMED)
  b.close_node()
  b.close_node()
  b.finish()
}

///|
fn cov_validate_empty() -> CstTree {
  CstBuilder::new(b"", LangId::Json).finish()
}

///|
fn cov_validate_patch(tree : CstTree, id : Int32, patch : CstNode) -> CstTree {
  let n = tree.nodes.length()
  let arr = FixedArray::make(n, tree.nodes[0])
  for i = 0; i < n; i = i + 1 {
    arr[i] = tree.nodes[i]
  }
  arr[id] = patch
  {
    source: tree.source,
    lang: tree.lang,
    nodes: arr,
    kinds: tree.kinds,
    fields: tree.fields,
    nodes_by_kind: None,
    error_count: tree.error_count,
    line_index: None,
  }
}

///|
fn cov_rejects(tree : CstTree) -> Bool {
  validate_cst_invariants(tree) catch {
    _ => return true
  }
  false
}

///|
test "coverage: empty tree is trivially valid" {
  assert_true(!cov_rejects(cov_validate_empty()))
}

///|
test "coverage: root with a parent is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 0, { ..t.node(0), parent: 1, })),
  )
}

///|
test "coverage: invalid kind and field ids are rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 1, { ..t.node(1), kind_id: 99, })),
  )
  assert_true(
    cov_rejects(cov_validate_patch(t, 1, { ..t.node(1), field_id: 99, })),
  )
}

///|
test "coverage: out-of-range root span is rejected" {
  let t = cov_validate_base()
  assert_true(cov_rejects(cov_validate_patch(t, 0, { ..t.node(0), end: 99, })))
}

///|
test "coverage: span not on a UTF-8 boundary is rejected" {
  let b = CstBuilder::new(b"\xC3\xA9", LangId::Json)
  b.open_node("program", "", 0, 2, FLAG_NAMED)
  b.close_node()
  let t = b.finish()
  assert_true(!cov_rejects(t))
  assert_true(cov_rejects(cov_validate_patch(t, 0, { ..t.node(0), start: 1, })))
}

///|
test "coverage: invalid subtree_end is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 0, { ..t.node(0), subtree_end: 99, })),
  )
}

///|
test "coverage: leaf with a non-unit subtree interval is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 1, { ..t.node(1), subtree_end: 3, })),
  )
}

///|
test "coverage: first_child must be the pre-order successor" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 0, { ..t.node(0), first_child: 2, })),
  )
}

///|
test "coverage: child with the wrong parent is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 1, { ..t.node(1), parent: 2, })),
  )
}

///|
test "coverage: first child with a prev_sibling is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 1, { ..t.node(1), prev_sibling: 2, })),
  )
}

///|
test "coverage: broken prev_sibling link is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 2, { ..t.node(2), prev_sibling: 0, })),
  )
}

///|
test "coverage: overlapping sibling spans are rejected" {
  let t = cov_validate_base()
  assert_true(cov_rejects(cov_validate_patch(t, 2, { ..t.node(2), start: 0, })))
}

///|
test "coverage: child escaping the parent span is rejected" {
  let b = CstBuilder::new(b"xyz", LangId::Json)
  b.open_node("program", "", 2, 2, FLAG_NAMED)
  b.open_node("a", "", 2, 2, FLAG_NAMED)
  b.close_node()
  b.open_node("b", "", 2, 3, FLAG_NAMED)
  b.close_node()
  b.close_node()
  let t = b.finish()
  assert_true(cov_rejects(t))
}

///|
test "coverage: subtree not ending after its last child is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(
      cov_validate_patch(t, 1, { ..t.node(1), next_sibling: NO_NODE, }),
    ),
  )
}

///|
test "coverage: incorrect subtree_mask is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(cov_validate_patch(t, 0, { ..t.node(0), subtree_mask: 0UL, })),
  )
}

///|
test "coverage: incorrect structural_hash is rejected" {
  let t = cov_validate_base()
  assert_true(
    cov_rejects(
      cov_validate_patch(t, 1, { ..t.node(1), structural_hash: 0UL, }),
    ),
  )
}

///|
test "coverage: foreign node in the inverted index is rejected" {
  let t = cov_validate_base()
  let index : FixedArray[Array[Int32]] = FixedArray::make(3, [])
  index[0] = [2]
  let corrupted = {
    source: t.source,
    lang: t.lang,
    nodes: t.nodes,
    kinds: t.kinds,
    fields: t.fields,
    nodes_by_kind: Some(index),
    error_count: t.error_count,
    line_index: None,
  }
  assert_true(cov_rejects(corrupted))
}
