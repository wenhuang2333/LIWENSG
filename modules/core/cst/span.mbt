///|
/// A strictly left-closed, right-open UTF-8 byte interval `[start, end)`.
///
/// Invariant: `0 <= start <= end`, and both ends lie on UTF-8 code point
/// boundaries of the source bytes.
#valtype
#derive(Eq, Compare, Hash, @debug.Debug)
pub(all) struct ByteSpan {
  start : Int32
  end : Int32
}

///|
pub fn ByteSpan::new(start : Int32, end : Int32) -> ByteSpan {
  { start, end, }
}

///|
pub fn ByteSpan::length(self : ByteSpan) -> Int32 {
  self.end - self.start
}

///|
pub fn ByteSpan::is_empty(self : ByteSpan) -> Bool {
  self.start >= self.end
}

///|
pub fn ByteSpan::contains(self : ByteSpan, offset : Int32) -> Bool {
  offset >= self.start && offset < self.end
}

///|
/// True when the two spans share at least one byte. Empty spans never overlap.
pub fn ByteSpan::overlaps(self : ByteSpan, other : ByteSpan) -> Bool {
  !self.is_empty() &&
  !other.is_empty() &&
  self.start < other.end &&
  other.start < self.end
}

///|
/// True when `self` fully contains `other`.
pub fn ByteSpan::contains_span(self : ByteSpan, other : ByteSpan) -> Bool {
  self.start <= other.start && other.end <= self.end
}

///|
/// A node's 0-based DFS pre-order index in `CstTree.nodes`.
/// `NO_NODE` (-1) means the empty pointer; node 0 is always the root.
#derive(Eq, Compare, Hash, @debug.Debug)
pub(all) struct NodeId(Int32)

///|
pub const NO_NODE : Int32 = -1

///|
pub fn NodeId::new(value : Int32) -> NodeId {
  NodeId(value)
}

///|
pub fn NodeId::to_int(self : NodeId) -> Int32 {
  let NodeId(value) = self
  value
}

///|
pub fn NodeId::is_none(self : NodeId) -> Bool {
  self.to_int() == NO_NODE
}

///|
/// Named syntax node (as opposed to an anonymous keyword or punctuation).
pub const FLAG_NAMED : UInt32 = 1U << 0

///|
/// Comment / whitespace / separator. Transparent to matching, preserved by
/// rewriting.
pub const FLAG_TRIVIA : UInt32 = 1U << 1

///|
/// Parser error-recovery node.
pub const FLAG_ERROR : UInt32 = 1U << 2

///|
/// Token the parser inserted to recover from a syntax error.
pub const FLAG_MISSING : UInt32 = 1U << 3

///|
/// Physical leaf node (`first_child == NO_NODE`).
pub const FLAG_LEAF : UInt32 = 1U << 4

///|
/// Merge overlapping or touching spans into a sorted, disjoint list.
pub fn merge_overlapping_spans(spans : Array[ByteSpan]) -> Array[ByteSpan] {
  let sorted = spans.copy()
  sorted.sort()
  let out : Array[ByteSpan] = Array()
  for span in sorted {
    if span.is_empty() {
      continue
    }
    match out.last() {
      Some(prev) =>
        if span.start <= prev.end {
          if span.end > prev.end {
            out[out.length() - 1] = { start: prev.start, end: span.end, }
          }
        } else {
          out.push(span)
        }
      None => out.push(span)
    }
  }
  out
}
