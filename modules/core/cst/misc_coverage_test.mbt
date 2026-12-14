///|
/// Coverage for the `ByteSpan` geometry helpers.
test "coverage: ByteSpan geometry" {
  let s = @cst.ByteSpan::new(2, 6)
  assert_eq(s.length(), 4)
  assert_true(!s.is_empty())
  assert_true(@cst.ByteSpan::new(4, 4).is_empty())
  assert_true(s.contains(2))
  assert_true(s.contains(5))
  assert_true(!s.contains(6))
  let other = @cst.ByteSpan::new(4, 9)
  assert_true(s.overlaps(other))
  assert_true(!s.overlaps(@cst.ByteSpan::new(6, 9)))
  assert_true(!@cst.ByteSpan::new(6, 6).overlaps(other))
  assert_true(@cst.ByteSpan::new(0, 10).contains_span(s))
  assert_true(!s.contains_span(@cst.ByteSpan::new(0, 10)))
}

///|
/// Coverage for `merge_overlapping_spans`: empty input, empty spans,
/// overlapping extension, touching merge and disjoint ordering.
test "coverage: merge_overlapping_spans" {
  let empty : Array[@cst.ByteSpan] = []
  assert_eq(@cst.merge_overlapping_spans(empty).length(), 0)
  let merged = @cst.merge_overlapping_spans([
    @cst.ByteSpan::new(10, 12),
    @cst.ByteSpan::new(0, 3),
    @cst.ByteSpan::new(2, 5),
    @cst.ByteSpan::new(5, 7),
    @cst.ByteSpan::new(4, 4),
    @cst.ByteSpan::new(20, 21),
  ])
  assert_eq(merged.length(), 3)
  assert_eq(merged[0], @cst.ByteSpan::new(0, 7))
  assert_eq(merged[1], @cst.ByteSpan::new(10, 12))
  assert_eq(merged[2], @cst.ByteSpan::new(20, 21))
}

///|
/// Coverage for `NodeId` and the `NO_NODE` sentinel.
test "coverage: NodeId sentinel" {
  assert_eq(@cst.NodeId::new(7).to_int(), 7)
  assert_true(@cst.NodeId::new(0).is_none() == false)
  assert_true(@cst.NodeId::new(@cst.NO_NODE).is_none())
}

///|
/// Coverage for the out-of-range clamping in `LineIndex`.
test "coverage: LineIndex clamps offsets and line numbers" {
  let li = @cst.LineIndex::from_bytes(b"a\xC3\xA9b\ncd\ne")
  // Negative and past-the-end byte offsets clamp to the first/last byte.
  assert_eq(li.byte_to_ts_point(-5), (0, 0))
  assert_eq(li.byte_to_ts_point(999), (2, 1))
  assert_eq(li.byte_to_utf16_pos(-1), (1, 1))
  assert_eq(li.byte_to_utf16_pos(999), (3, 2))
  // 2-byte UTF-8 character contributes one UTF-16 unit.
  assert_eq(li.byte_to_utf16_pos(3), (1, 3))
  // Non-positive and too-large line numbers clamp to the first/last line.
  let first = li.line_to_byte_span(0)
  assert_eq(first.start, 0)
  assert_eq(first.end, 4)
  let last = li.line_to_byte_span(99)
  assert_eq(last.start, 8)
  assert_eq(last.end, 9)
}

///|
/// Coverage for `dump_cst_sexp` escaping, truncation, flag rendering and the
/// empty-tree sentinel, plus `dump_cst_text`.
test "coverage: CST dump escaping and empty tree" {
  let empty = @cst.CstBuilder::new(b"", @cst.LangId::Json).finish()
  assert_eq(@cst.dump_cst_sexp(empty), "<empty cst>\n")

  let src = b"a\tb\r\n\"0123456789012345678901234567890123456789012345678"
  let len = src.length()
  let b = @cst.CstBuilder::new(src, @cst.LangId::Json)
  b.open_node("root", "", 0, len, @cst.FLAG_NAMED)
  b.open_node(
    "tok",
    "",
    0,
    len,
    @cst.FLAG_TRIVIA | @cst.FLAG_ERROR | @cst.FLAG_MISSING,
  )
  b.close_node()
  b.close_node()
  let tree = b.finish()
  let dump = @cst.dump_cst_sexp(tree)
  assert_true(dump.contains("TRIVIA|ERROR|MISSING"))
  assert_true(dump.contains("\\t"))
  assert_true(dump.contains("\\r"))
  assert_true(dump.contains("\\n"))
  assert_true(dump.contains("\\\""))
  assert_true(dump.contains("..."))
  assert_eq(
    @cst.dump_cst_text(tree),
    "a\tb\r\n\"0123456789012345678901234567890123456789012345678",
  )
}
