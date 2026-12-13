///|
test "utf16 map ascii fast path" {
  let m = @cst.Utf16ToUtf8Map::from_utf8(b"abc"[:])
  assert_true(m.is_ascii_fast_path())
  assert_eq(m.utf16_len(), 3)
  assert_eq(m.to_utf8(0), 0)
  assert_eq(m.to_utf8(3), 3)
}

///|
test "utf16 map cjk and emoji" {
  let m = @cst.Utf16ToUtf8Map::from_utf8(b"a\xE4\xB8\xAD\xF0\x9F\x98\x80b"[:])
  assert_eq(m.utf16_len(), 5)
  assert_eq(m.to_utf8(0), 0)
  assert_eq(m.to_utf8(1), 1)
  assert_eq(m.to_utf8(2), 4)
  assert_eq(m.to_utf8(3), 4)
  assert_eq(m.to_utf8(4), 8)
  assert_eq(m.to_utf8(5), 9)
}

///|
test "utf16 map bom" {
  let m = @cst.Utf16ToUtf8Map::from_utf8(b"\xEF\xBB\xBFab"[:])
  assert_eq(m.bom_offset(), 3)
  assert_eq(m.to_utf8(0), 3)
  assert_eq(m.to_utf8(1), 4)
  assert_eq(m.to_utf8(2), 5)
}

///|
test "line index lf and crlf" {
  let src = b"a\nbc\r\nd"
  let li = @cst.LineIndex::from_bytes(src)
  assert_eq(li.line_count(), 3)
  assert_eq(li.byte_to_ts_point(0), (0, 0))
  assert_eq(li.byte_to_ts_point(2), (1, 0))
  assert_eq(li.byte_to_ts_point(6), (2, 0))
  let span = li.line_to_byte_span(1)
  assert_eq(span.start, 0)
  assert_eq(span.end, 1)
  assert_eq(@cst.advance_ts_point((0, 0), b"ab\ncd"[:]), (1, 2))
}

///|
test "line index utf16 columns" {
  let src = b"a\xE4\xB8\xAD\nxy"
  let li = @cst.LineIndex::from_bytes(src)
  assert_eq(li.byte_to_utf16_pos(0), (1, 1))
  assert_eq(li.byte_to_utf16_pos(4), (1, 3))
  assert_eq(li.byte_to_utf16_pos(5), (2, 1))
  let span = li.line_to_byte_span(1)
  assert_eq(span.start, 0)
  assert_eq(span.end, 4)
}

///|
test "merge overlapping spans" {
  let spans : Array[@cst.ByteSpan] = [
    { start: 10, end: 12, },
    { start: 0, end: 5, },
    { start: 3, end: 8, },
    { start: 12, end: 14, },
  ]
  let merged = @cst.merge_overlapping_spans(spans)
  assert_eq(merged.length(), 2)
  assert_eq(merged[0].start, 0)
  assert_eq(merged[0].end, 8)
  assert_eq(merged[1].start, 10)
  assert_eq(merged[1].end, 14)
}
