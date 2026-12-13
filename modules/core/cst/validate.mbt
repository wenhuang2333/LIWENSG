///|
/// Raised when a `CstTree` violates one of the five formal invariants.
#derive(@debug.Debug)
pub(all) suberror CstInvariantError {
  CstInvariantError(String)
}

///|
/// True when `pos` lies on a UTF-8 code point boundary.
fn is_utf8_boundary(bytes : BytesView, pos : Int32) -> Bool {
  if pos < 0 || pos >= bytes.length() {
    return true
  }
  (bytes[pos].to_int() & 0xC0) != 0x80
}

///|
/// Recompute the trivia-free Merkle structural hash bottom-up.
fn recompute_hashes(tree : CstTree) -> FixedArray[UInt64] {
  let n = tree.node_count().to_int()
  let hashes = FixedArray::make(n, 0UL)
  let mut i = n - 1
  while i >= 0 {
    let node = tree.node(i.to_int())
    let terms : Array[UInt64] = Array()
    let mut child = node.first_child
    while child != NO_NODE {
      let c = tree.node(child)
      if !c.is_trivia() {
        let field_u = c.field_id.to_int().to_uint64()
        terms.push(hashes[child.to_int()] ^ @hash.rotl64(field_u, 13))
      }
      child = c.next_sibling
    }
    let kind_u = node.kind_id.to_int().to_uint64()
    let hash = if terms.is_empty() {
      @hash.avalanche64(
        @hash.xxh64(tree.source_slice(node.span()), seed=0UL) ^
        @hash.rotl64(kind_u, 17),
      )
    } else {
      let m_u = terms.length().to_uint64()
      let mut acc = @hash.avalanche64(
        (kind_u * @hash.PRIME64_1) ^ (m_u * @hash.PRIME64_2),
      )
      for term in terms {
        acc = @hash.avalanche64(acc ^ term)
      }
      acc
    }
    hashes[i] = hash
    i = i - 1
  }
  hashes
}

///|
fn fail(message : String) -> Unit raise CstInvariantError {
  raise CstInvariantError::CstInvariantError(message)
}

///|
/// Validate all five mathematical invariants documented in `doc/03` §2.2.
pub fn validate_cst_invariants(tree : CstTree) -> Unit raise CstInvariantError {
  let n = tree.node_count().to_int()
  let bytes = tree.source[:]
  let src_len = bytes.length()
  if n == 0 {
    return
  }
  let root = tree.node(0)
  if root.parent != NO_NODE {
    fail("root node has a parent: " + root.parent.to_string())
  }
  let recomputed = recompute_hashes(tree)
  for i = 0; i < n; i = i + 1 {
    let id = i.to_int()
    let node = tree.node(id)
    // --- basic metadata ranges ---
    if node.kind_id < 0 || node.kind_id >= tree.kind_count() {
      fail(
        "node #" +
        i.to_string() +
        " has invalid kind_id " +
        node.kind_id.to_string(),
      )
    }
    if node.field_id < 0 || node.field_id >= tree.fields.length() {
      fail(
        "node #" +
        i.to_string() +
        " has invalid field_id " +
        node.field_id.to_string(),
      )
    }
    // --- invariant 2: span bounds and UTF-8 boundaries ---
    if node.start < 0 || node.end < node.start || node.end > src_len {
      fail(
        "node #" +
        i.to_string() +
        " has invalid span [" +
        node.start.to_string() +
        "," +
        node.end.to_string() +
        ")",
      )
    }
    if !is_utf8_boundary(bytes, node.start.to_int()) ||
      !is_utf8_boundary(bytes, node.end.to_int()) {
      fail("node #" + i.to_string() + " span is not on UTF-8 boundaries")
    }
    // --- invariant 1: Euler contiguity ---
    if node.subtree_end <= id || node.subtree_end > n.to_int() {
      fail(
        "node #" +
        i.to_string() +
        " has invalid subtree_end " +
        node.subtree_end.to_string(),
      )
    }
    let mut prev_end = node.start
    let mut prev_child = NO_NODE
    if node.first_child == NO_NODE {
      if node.subtree_end != id + 1 {
        fail("leaf node #" + i.to_string() + " has non-unit subtree interval")
      }
    } else {
      let first = node.first_child
      if first != id + 1 {
        fail(
          "node #" + i.to_string() + " first_child is not pre-order successor",
        )
      }
      let mut child = first
      let mut expected = id + 1
      let mut first_child = true
      while child != NO_NODE {
        if child != expected {
          fail("node #" + i.to_string() + " child chain is not contiguous")
        }
        let c = tree.node(child)
        if c.parent != id {
          fail(
            "node #" +
            i.to_string() +
            " child #" +
            child.to_string() +
            " has wrong parent",
          )
        }
        // --- invariant 3: sibling coherence ---
        if first_child {
          if c.prev_sibling != NO_NODE {
            fail("first child #" + child.to_string() + " has a prev_sibling")
          }
        } else if c.prev_sibling != prev_child {
          fail("node #" + child.to_string() + " has a broken prev_sibling link")
        }
        if prev_child != NO_NODE {
          let p = tree.node(prev_child)
          if p.next_sibling != child {
            fail(
              "node #" +
              prev_child.to_string() +
              " has a broken next_sibling link",
            )
          }
        }
        // --- invariant 2: child span monotonicity ---
        if c.start < prev_end {
          fail(
            "node #" +
            child.to_string() +
            " span starts before its previous sibling ends",
          )
        }
        if c.end > node.end || c.start < node.start {
          fail("node #" + child.to_string() + " escapes its parent span")
        }
        prev_end = c.end
        prev_child = child
        expected = c.subtree_end.to_int()
        child = c.next_sibling
        first_child = false
      }
      if expected != node.subtree_end.to_int() {
        fail(
          "node #" +
          i.to_string() +
          " subtree does not end after its last child",
        )
      }
      if prev_end > node.end {
        fail("node #" + i.to_string() + " last child ends after the parent")
      }
    }
    // --- invariant 4: Bloom mask ---
    let mut mask = kind_bloom_bit(node.kind_id)
    let mut child = node.first_child
    while child != NO_NODE {
      let c = tree.node(child)
      mask = mask | c.subtree_mask
      child = c.next_sibling
    }
    if mask != node.subtree_mask {
      fail("node #" + i.to_string() + " has an incorrect subtree_mask")
    }
    // --- invariant 5: Merkle hash ---
    if recomputed[i] != node.structural_hash {
      fail("node #" + i.to_string() + " has an incorrect structural_hash")
    }
  }
  // --- inverted index consistency ---
  for k = 0; k < tree.kind_count().to_int(); k = k + 1 {
    for id in tree.nodes_of_kind(k.to_int()) {
      let node = tree.node(id)
      if node.kind_id != k.to_int() {
        fail("nodes_by_kind[" + k.to_string() + "] contains a foreign node")
      }
    }
  }
}
