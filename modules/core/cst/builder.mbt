///|
/// An open node frame used by `CstBuilder` (implementation detail).
priv struct OpenFrame {
  node_idx : Int32
  mut last_child : Int32
  mut named_child_count : Int32
  mut eff_child_count : Int32
  mut subtree_mask : UInt64
  merkle_terms : Array[UInt64]
  named_children : Array[Int32]
}

///|
/// Non-recursive single-pass arena builder shared by both frontends.
///
/// Opening a node and closing it in DFS pre-order automatically fills all
/// five formal invariants (Euler interval, sibling links, Bloom mask,
/// named-child indices and the trivia-free Merkle hash).
pub struct CstBuilder {
  priv source : Bytes
  priv lang : LangId
  priv kinds : InternTable
  priv fields : InternTable
  priv nodes : Array[CstNode]
  priv frame_stack : Array[OpenFrame]
  priv mut error_count : Int32
}

///|
pub fn CstBuilder::new(source : Bytes, lang : LangId) -> CstBuilder {
  let fields = InternTable::new()
  let _ = fields.intern("")
  {
    source,
    lang,
    kinds: InternTable::new(),
    fields,
    nodes: Array(),
    frame_stack: Array(),
    error_count: 0,
  }
}

///|
pub fn CstBuilder::source_len(self : CstBuilder) -> Int32 {
  self.source.length()
}

///|
pub fn CstBuilder::error_count(self : CstBuilder) -> Int32 {
  self.error_count
}

///|
/// Merge parser diagnostics that are not represented by explicit error nodes.
pub fn CstBuilder::add_external_errors(
  self : CstBuilder,
  delta : Int32,
) -> Unit {
  if delta > 0 {
    self.error_count = self.error_count + delta
  }
}

///|
fn clamp_offset(value : Int32, limit : Int32) -> Int32 {
  if value < 0 {
    0
  } else if value > limit {
    limit
  } else {
    value
  }
}

///|
/// Open one node at the current cursor. The caller must eventually call
/// `close_node` the same number of times.
pub fn CstBuilder::open_node(
  self : CstBuilder,
  kind_name : String,
  field_name : String,
  start : Int32,
  end : Int32,
  flags : UInt32,
) -> Unit {
  let limit = self.source_len()
  let s = clamp_offset(start, limit)
  let mut e = clamp_offset(end, limit)
  if e < s {
    e = s
  }
  let kind_id = self.kinds.intern(kind_name)
  let field_id = if field_name == "" {
    0
  } else {
    self.fields.intern(field_name)
  }
  let idx = self.nodes.length()
  let parent_idx = if self.frame_stack.is_empty() {
    NO_NODE
  } else {
    self.frame_stack[self.frame_stack.length() - 1].node_idx
  }
  let mut named_index : Int32 = NO_NODE
  let mut prev_sibling : Int32 = NO_NODE
  let mut is_named_non_trivia = false
  if !self.frame_stack.is_empty() {
    let parent = self.frame_stack[self.frame_stack.length() - 1]
    prev_sibling = parent.last_child
    if (flags & FLAG_NAMED) != 0U && (flags & FLAG_TRIVIA) == 0U {
      named_index = parent.named_child_count
      is_named_non_trivia = true
    }
  }
  let node : CstNode = {
    kind_id,
    field_id,
    start: s,
    end: e,
    flags,
    parent: parent_idx,
    first_child: NO_NODE,
    next_sibling: NO_NODE,
    prev_sibling,
    subtree_end: idx + 1,
    named_index,
    named_sibling_count: 0,
    subtree_mask: kind_bloom_bit(kind_id),
    structural_hash: 0UL,
  }
  self.nodes.push(node)
  if (flags & (FLAG_ERROR | FLAG_MISSING)) != 0U {
    self.error_count = self.error_count + 1
  }
  if !self.frame_stack.is_empty() {
    let parent = self.frame_stack[self.frame_stack.length() - 1]
    if parent.last_child == NO_NODE {
      let p = self.nodes[parent.node_idx]
      self.nodes[parent.node_idx] = { ..p, first_child: idx, }
    } else {
      let prev = self.nodes[parent.last_child]
      self.nodes[parent.last_child] = { ..prev, next_sibling: idx, }
    }
    parent.last_child = idx
    if is_named_non_trivia {
      parent.named_children.push(idx)
      parent.named_child_count = parent.named_child_count + 1
    }
  }
  self.frame_stack.push({
    node_idx: idx,
    last_child: NO_NODE,
    named_child_count: 0,
    eff_child_count: 0,
    subtree_mask: 0UL,
    merkle_terms: Array(),
    named_children: Array(),
  })
}

///|
/// Close the innermost open node, backfilling Euler end, Bloom mask, Merkle
/// hash and named-sibling counts.
pub fn CstBuilder::close_node(self : CstBuilder) -> Unit {
  if self.frame_stack.is_empty() {
    return
  }
  let frame = self.frame_stack.pop().unwrap()
  let idx = frame.node_idx
  let node = self.nodes[idx]
  let m = frame.eff_child_count
  let hash = if m == 0 {
    let kind_u = node.kind_id.to_int().to_uint64()
    @hash.avalanche64(
      @hash.xxh64(self.source[node.start:node.end], seed=0UL) ^
      @hash.rotl64(kind_u, 17),
    )
  } else {
    let kind_u = node.kind_id.to_int().to_uint64()
    let m_u = m.to_int().to_uint64()
    let mut acc = @hash.avalanche64(
      (kind_u * @hash.PRIME64_1) ^ (m_u * @hash.PRIME64_2),
    )
    for term in frame.merkle_terms {
      acc = @hash.avalanche64(acc ^ term)
    }
    acc
  }
  let is_leaf = node.first_child == NO_NODE
  self.nodes[idx] = {
    ..node,
    subtree_end: self.nodes.length(),
    subtree_mask: kind_bloom_bit(node.kind_id) | frame.subtree_mask,
    structural_hash: hash,
    flags: if is_leaf {
      node.flags | FLAG_LEAF
    } else {
      node.flags
    },
  }
  let nsc = frame.named_child_count
  for child in frame.named_children {
    let c = self.nodes[child]
    self.nodes[child] = { ..c, named_sibling_count: nsc, }
  }
  if !self.frame_stack.is_empty() {
    let parent = self.frame_stack[self.frame_stack.length() - 1]
    parent.subtree_mask = parent.subtree_mask |
      kind_bloom_bit(node.kind_id) |
      frame.subtree_mask
    if !node.is_trivia() {
      parent.eff_child_count = parent.eff_child_count + 1
      let field_u = node.field_id.to_int().to_uint64()
      parent.merkle_terms.push(hash ^ @hash.rotl64(field_u, 13))
    }
  }
}

///|
/// Freeze the arena. Any frames left open are closed first.
pub fn CstBuilder::finish(self : CstBuilder) -> CstTree {
  while !self.frame_stack.is_empty() {
    self.close_node()
  }
  let nodes = FixedArray::from_array(self.nodes[:])
  let kind_count = self.kinds.length()
  let nodes_by_kind = FixedArray::makei(kind_count.to_int(), _i => Array())
  for i = 0; i < self.nodes.length(); i = i + 1 {
    let node = self.nodes[i]
    let k = node.kind_id.to_int()
    if k >= 0 && k < kind_count.to_int() {
      nodes_by_kind[k].push(i)
    }
  }
  {
    source: self.source,
    lang: self.lang,
    nodes,
    kinds: self.kinds,
    fields: self.fields,
    nodes_by_kind,
    error_count: self.error_count,
    line_index: None,
  }
}
