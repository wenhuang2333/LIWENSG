///|
/// One node in the contiguous CST arena.
///
/// The layout is 13 primitive fields; `#valtype` removes the GC object header,
/// keeping every node close to a single 64-byte cache line.
#valtype
pub struct CstNode {
  kind_id : Int32
  field_id : Int32
  start : Int32
  end : Int32
  flags : UInt32
  parent : Int32
  first_child : Int32
  next_sibling : Int32
  prev_sibling : Int32
  subtree_end : Int32
  named_index : Int32
  named_sibling_count : Int32
  subtree_mask : UInt64
  structural_hash : UInt64
}

///|
pub fn CstNode::kind_id(self : CstNode) -> Int32 {
  self.kind_id
}

///|
pub fn CstNode::field_id(self : CstNode) -> Int32 {
  self.field_id
}

///|
pub fn CstNode::start(self : CstNode) -> Int32 {
  self.start
}

///|
pub fn CstNode::end(self : CstNode) -> Int32 {
  self.end
}

///|
pub fn CstNode::flags(self : CstNode) -> UInt32 {
  self.flags
}

///|
pub fn CstNode::span(self : CstNode) -> ByteSpan {
  { start: self.start, end: self.end, }
}

///|
pub fn CstNode::parent_id(self : CstNode) -> Int32 {
  self.parent
}

///|
pub fn CstNode::first_child_id(self : CstNode) -> Int32 {
  self.first_child
}

///|
pub fn CstNode::next_sibling_id(self : CstNode) -> Int32 {
  self.next_sibling
}

///|
pub fn CstNode::prev_sibling_id(self : CstNode) -> Int32 {
  self.prev_sibling
}

///|
pub fn CstNode::subtree_end(self : CstNode) -> Int32 {
  self.subtree_end
}

///|
pub fn CstNode::named_index(self : CstNode) -> Int32 {
  self.named_index
}

///|
pub fn CstNode::named_sibling_count(self : CstNode) -> Int32 {
  self.named_sibling_count
}

///|
pub fn CstNode::subtree_mask(self : CstNode) -> UInt64 {
  self.subtree_mask
}

///|
pub fn CstNode::structural_hash(self : CstNode) -> UInt64 {
  self.structural_hash
}

///|
pub fn CstNode::is_named(self : CstNode) -> Bool {
  (self.flags & FLAG_NAMED) != 0U
}

///|
pub fn CstNode::is_trivia(self : CstNode) -> Bool {
  (self.flags & FLAG_TRIVIA) != 0U
}

///|
pub fn CstNode::is_error(self : CstNode) -> Bool {
  (self.flags & FLAG_ERROR) != 0U
}

///|
pub fn CstNode::is_missing(self : CstNode) -> Bool {
  (self.flags & FLAG_MISSING) != 0U
}

///|
pub fn CstNode::is_leaf(self : CstNode) -> Bool {
  (self.flags & FLAG_LEAF) != 0U
}

///|
pub fn CstNode::has_flag(self : CstNode, flag : UInt32) -> Bool {
  (self.flags & flag) != 0U
}

///|
/// A bijective string interning table shared by kinds and fields.
pub struct InternTable {
  id_to_name : Array[String]
  name_to_id : Map[String, Int32]
}

///|
pub fn InternTable::new() -> InternTable {
  { id_to_name: Array(), name_to_id: Map([]), }
}

///|
pub fn InternTable::intern(self : InternTable, name : String) -> Int32 {
  match self.name_to_id.get(name) {
    Some(id) => id
    None => {
      let id = self.id_to_name.length().to_int()
      self.id_to_name.push(name)
      self.name_to_id.set(name, id)
      id
    }
  }
}

///|
pub fn InternTable::name_of(self : InternTable, id : Int32) -> String {
  let idx = id.to_int()
  if idx >= 0 && idx < self.id_to_name.length() {
    self.id_to_name[idx]
  } else {
    ""
  }
}

///|
pub fn InternTable::id_of(self : InternTable, name : String) -> Int32? {
  self.name_to_id.get(name)
}

///|
pub fn InternTable::length(self : InternTable) -> Int32 {
  self.id_to_name.length().to_int()
}

///|
/// Deep-copy the interning table (arrays and reverse map), preserving every
/// existing id. Used to seed an incremental builder without mutating the old
/// tree's tables.
pub fn InternTable::copy(self : InternTable) -> InternTable {
  { id_to_name: self.id_to_name.copy(), name_to_id: self.name_to_id.copy(), }
}

///|
/// 64-bit Bloom feature bit for a kind id.
pub fn kind_bloom_bit(kind_id : Int32) -> UInt64 {
  1UL << (kind_id.to_int() & 63)
}
