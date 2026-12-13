///|
fn forest_tree() -> (@cst.CstTree, Bytes) {
  let text = "abcdefghij"
  let bytes = @utf8.encode(text)
  let b = @cst.CstBuilder::new(bytes, @cst.LangId::Custom("mock"))
  b.open_node("root", "", 0, 10, @cst.FLAG_NAMED)
  b.open_node("lhs", "left", 0, 4, @cst.FLAG_NAMED)
  b.close_node()
  b.open_node("rhs", "right", 5, 10, @cst.FLAG_NAMED)
  b.close_node()
  b.close_node()
  (b.finish(), bytes)
}

///|
fn candidate(
  rule_id : String,
  node_id : Int32,
  span : @cst.ByteSpan,
  template : String,
  captures : Map[String, @matcher.Capture],
) -> @rewriter.CandidateEdit {
  {
    rule_id,
    rule_priority: 0,
    node_id,
    span,
    node_hash: 0UL,
    context_hash: 0UL,
    template,
    transforms: Map([]),
    captures,
  }
}

///|
test "candidate ordering is start asc end desc node asc" {
  let a = candidate("r", 2, @cst.ByteSpan::new(0, 5), "x", Map([]))
  let b = candidate("r", 1, @cst.ByteSpan::new(0, 5), "x", Map([]))
  let c = candidate("r", 3, @cst.ByteSpan::new(0, 8), "x", Map([]))
  let d = candidate("r", 4, @cst.ByteSpan::new(2, 3), "x", Map([]))
  let sorted = [a, b, c, d]
  sorted.sort_by(@rewriter.compare_candidate_edits)
  assert_eq(sorted[0].span.end, 8)
  assert_eq(sorted[0].node_id, 3)
  assert_eq(sorted[1].node_id, 1)
  assert_eq(sorted[2].node_id, 2)
  assert_eq(sorted[3].span.start, 2)
}

///|
test "nested edit composes into an equal-span capture" {
  let (tree, bytes) = forest_tree()
  let captures : Map[String, @matcher.Capture] = Map([])
  captures.set("X", @matcher.Single(1))
  captures.set("Y", @matcher.Single(2))
  let outer = candidate(
    "outer",
    0,
    @cst.ByteSpan::new(0, 10),
    "$X - $Y",
    captures,
  )
  let inner = candidate(
    "inner",
    1,
    @cst.ByteSpan::new(0, 4),
    "IN",
    Map([]),
  )
  let (patches, deferred) = @rewriter.resolve_and_compose(
    bytes,
    tree,
    [outer, inner],
  )
  assert_eq(deferred.length(), 0)
  assert_eq(patches.length(), 1)
  assert_eq(patches[0].span.start, 0)
  assert_eq(patches[0].span.end, 10)
  let output = @rewriter.apply_disjoint_patches(bytes, patches)
  assert_eq(output, b"IN - fghij")
}

///|
test "nested edit inside one capture composes and preserves the other" {
  let (tree, bytes) = forest_tree()
  let captures : Map[String, @matcher.Capture] = Map([])
  captures.set("X", @matcher.Single(1))
  captures.set("Y", @matcher.Single(2))
  let outer = candidate(
    "outer",
    0,
    @cst.ByteSpan::new(0, 10),
    "f($X; $Y)",
    captures,
  )
  let inner = candidate("inner", 2, @cst.ByteSpan::new(5, 10), "R", Map([]))
  let (patches, deferred) = @rewriter.resolve_and_compose(
    bytes,
    tree,
    [outer, inner],
  )
  assert_eq(deferred.length(), 0)
  assert_eq(patches.length(), 1)
  let output = @rewriter.apply_disjoint_patches(bytes, patches)
  assert_eq(output, b"f(abcd; R)")
}

///|
test "inner edit in a dead-code capture is dropped" {
  let (tree, bytes) = forest_tree()
  let captures : Map[String, @matcher.Capture] = Map([])
  captures.set("X", @matcher.Single(1))
  captures.set("Y", @matcher.Single(2))
  let outer = candidate("outer", 0, @cst.ByteSpan::new(0, 10), "$X!", captures)
  let inner = candidate("inner", 2, @cst.ByteSpan::new(5, 10), "R", Map([]))
  let (patches, deferred) = @rewriter.resolve_and_compose(
    bytes,
    tree,
    [outer, inner],
  )
  assert_eq(deferred.length(), 0)
  assert_eq(patches.length(), 1)
  let output = @rewriter.apply_disjoint_patches(bytes, patches)
  assert_eq(output, b"abcd!")
}

///|
test "repeated capture renders composed text once per reference" {
  let (tree, bytes) = forest_tree()
  let captures : Map[String, @matcher.Capture] = Map([])
  captures.set("X", @matcher.Single(1))
  let outer = candidate(
    "outer",
    0,
    @cst.ByteSpan::new(0, 10),
    "$X+$X",
    captures,
  )
  let inner = candidate("inner", 1, @cst.ByteSpan::new(0, 4), "IN", Map([]))
  let (patches, deferred) = @rewriter.resolve_and_compose(
    bytes,
    tree,
    [outer, inner],
  )
  assert_eq(deferred.length(), 0)
  assert_eq(patches.length(), 1)
  let output = @rewriter.apply_disjoint_patches(bytes, patches)
  assert_eq(output, b"IN+IN")
}

///|
test "partially overlapping edits defer the later candidate" {
  let (tree, bytes) = forest_tree()
  let a = candidate("a", 0, @cst.ByteSpan::new(0, 6), "AAA", Map([]))
  let b = candidate("b", 1, @cst.ByteSpan::new(4, 10), "BBB", Map([]))
  let (patches, deferred) = @rewriter.resolve_and_compose(bytes, tree, [a, b])
  assert_eq(patches.length(), 1)
  assert_eq(deferred.length(), 1)
  assert_eq(deferred[0].rule_id, "b")
  let output = @rewriter.apply_disjoint_patches(bytes, patches)
  assert_eq(output, b"AAAghij")
}

///|
test "same-span edits without capture containment defer the loser" {
  let (tree, bytes) = forest_tree()
  let a = candidate("a", 1, @cst.ByteSpan::new(0, 4), "AAA", Map([]))
  let b = candidate("b", 1, @cst.ByteSpan::new(0, 4), "BBB", Map([]))
  let (patches, deferred) = @rewriter.resolve_and_compose(bytes, tree, [a, b])
  assert_eq(patches.length(), 1)
  assert_eq(deferred.length(), 1)
  assert_eq(patches[0].rule_id, "a")
  assert_eq(deferred[0].rule_id, "b")
}
