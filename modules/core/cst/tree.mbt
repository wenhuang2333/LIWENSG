///|
/// The immutable, contiguous unified CST arena produced by every frontend.
pub struct CstTree {
  source : Bytes
  lang : LangId
  nodes : FixedArray[CstNode]
  kinds : InternTable
  fields : InternTable
  mut nodes_by_kind : FixedArray[Array[Int32]]?
  error_count : Int32
  mut line_index : LineIndex?
}

///|
pub fn CstTree::source(self : CstTree) -> Bytes {
  self.source
}

///|
pub fn CstTree::lang(self : CstTree) -> LangId {
  self.lang
}

///|
pub fn CstTree::node_count(self : CstTree) -> Int32 {
  self.nodes.length().to_int()
}

///|
pub fn CstTree::nodes(self : CstTree) -> ArrayView[CstNode] {
  self.nodes[:]
}

///|
pub fn CstTree::node(self : CstTree, id : Int32) -> CstNode {
  let idx = id.to_int()
  if idx < 0 || idx >= self.nodes.length() {
    abort("CstTree::node: node id out of bounds: " + id.to_string())
  }
  self.nodes[idx]
}

///|
pub fn CstTree::root(self : CstTree) -> CstNode {
  self.node(0)
}

///|
pub fn CstTree::error_count(self : CstTree) -> Int32 {
  self.error_count
}

///|
pub fn CstTree::kind_id(self : CstTree, name : String) -> Int32? {
  self.kinds.id_of(name)
}

///|
pub fn CstTree::field_id(self : CstTree, name : String) -> Int32? {
  self.fields.id_of(name)
}

///|
pub fn CstTree::kind_name_of(self : CstTree, kind_id : Int32) -> String {
  self.kinds.name_of(kind_id)
}

///|
pub fn CstTree::field_name_of(self : CstTree, field_id : Int32) -> String {
  self.fields.name_of(field_id)
}

///|
pub fn CstTree::kind_name(self : CstTree, id : Int32) -> String {
  let node = self.node(id)
  self.kinds.name_of(node.kind_id)
}

///|
pub fn CstTree::field_name(self : CstTree, id : Int32) -> String {
  let node = self.node(id)
  self.fields.name_of(node.field_id)
}

///|
/// Number of distinct interned kinds.
pub fn CstTree::kind_count(self : CstTree) -> Int32 {
  self.kinds.length()
}

///|
/// The tree's kind interning table (shared handle; callers must copy before
/// mutating). Used to seed an incremental `CstBuilder` so copied subtrees keep
/// their numeric kind ids.
pub fn CstTree::kinds_table(self : CstTree) -> InternTable {
  self.kinds
}

///|
/// The tree's field interning table (shared handle; callers must copy before
/// mutating).
pub fn CstTree::fields_table(self : CstTree) -> InternTable {
  self.fields
}

///|
pub fn CstTree::source_slice(self : CstTree, span : ByteSpan) -> BytesView {
  self.source[span.start.to_int():span.end.to_int()]
}

///|
/// Decode the exact source text of a node (lossy on malformed UTF-8).
pub fn CstTree::node_text(self : CstTree, id : Int32) -> String {
  let node = self.node(id)
  self.text_of_span(node.span())
}

///|
pub fn CstTree::text_of_span(self : CstTree, span : ByteSpan) -> String {
  @utf8.decode_lossy(self.source_slice(span))
}

///|
/// Lazily build (once) the dense kind → pre-order node-id index.
fn CstTree::nodes_by_kind_index(self : CstTree) -> FixedArray[Array[Int32]] {
  match self.nodes_by_kind {
    Some(index) => index
    None => {
      let kind_count = self.kinds.length().to_int()
      let index = FixedArray::makei(kind_count, _i => Array())
      let n = self.nodes.length()
      for i = 0; i < n; i = i + 1 {
        let k = self.nodes[i].kind_id.to_int()
        if k >= 0 && k < kind_count {
          index[k].push(i)
        }
      }
      self.nodes_by_kind = Some(index)
      index
    }
  }
}

///|
/// Dense inverted index: all pre-order node ids whose kind is `kind_id`.
pub fn CstTree::nodes_of_kind(
  self : CstTree,
  kind_id : Int32,
) -> ArrayView[Int32] {
  let index = self.nodes_by_kind_index()
  let idx = kind_id.to_int()
  if idx < 0 || idx >= index.length() {
    return []
  }
  index[idx][:]
}

///|
pub fn CstTree::nodes_of_kind_name(
  self : CstTree,
  name : String,
) -> Array[Int32] {
  match self.kinds.id_of(name) {
    Some(id) => self.nodes_by_kind_index()[id.to_int()].copy()
    None => Array()
  }
}

///|
/// Lazily built line index (single pass on first use).
pub fn CstTree::line_index(self : CstTree) -> LineIndex {
  match self.line_index {
    Some(li) => li
    None => {
      let li = LineIndex::from_bytes(self.source)
      self.line_index = Some(li)
      li
    }
  }
}

///|
/// True when `ancestor` strictly contains `descendant` in the Euler interval.
pub fn CstTree::is_ancestor(
  self : CstTree,
  ancestor : Int32,
  descendant : Int32,
) -> Bool {
  if ancestor == descendant {
    return false
  }
  let a = self.node(ancestor)
  descendant > ancestor && descendant < a.subtree_end
}

///|
/// Physical children in source order.
pub fn CstTree::children(self : CstTree, id : Int32) -> Array[Int32] {
  let out : Array[Int32] = Array()
  let node = self.node(id)
  let mut child = node.first_child
  while child != NO_NODE {
    out.push(child)
    child = self.node(child).next_sibling
  }
  out
}

///|
/// Named non-trivia children in source order.
pub fn CstTree::non_trivia_children(self : CstTree, id : Int32) -> Array[Int32] {
  let out : Array[Int32] = Array()
  let node = self.node(id)
  let mut child = node.first_child
  while child != NO_NODE {
    let c = self.node(child)
    if !c.is_trivia() {
      out.push(child)
    }
    child = c.next_sibling
  }
  out
}

///|
/// All named, non-trivia descendants in pre-order (explicit stack).
pub fn CstTree::named_descendants(self : CstTree, id : Int32) -> Array[Int32] {
  let out : Array[Int32] = Array()
  let end = self.node(id).subtree_end
  let mut i = id + 1
  while i < end {
    let node = self.node(i)
    if node.is_named() && !node.is_trivia() {
      out.push(i)
    }
    i = i + 1
  }
  out
}
