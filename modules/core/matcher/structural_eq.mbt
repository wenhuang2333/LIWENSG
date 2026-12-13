///|
/// Trivia-free structural equality of two nodes in the same tree.
///
/// A Merkle hash / kind-id fast reject eliminates virtually all unequal pairs
/// in O(1); surviving pairs are verified exactly with an explicit stack.
pub fn structural_eq(tree : @cst.CstTree, u : Int32, v : Int32) -> Bool {
  if u == v {
    return true
  }
  let nu = tree.node(u)
  let nv = tree.node(v)
  if nu.kind_id() != nv.kind_id() ||
    nu.structural_hash() != nv.structural_hash() {
    return false
  }
  let stack : Array[(Int32, Int32)] = [(u, v)]
  while !stack.is_empty() {
    let pair = stack.pop().unwrap()
    let (a, b) = pair
    if a == b {
      continue
    }
    let na = tree.node(a)
    let nb = tree.node(b)
    if na.kind_id() != nb.kind_id() ||
      na.structural_hash() != nb.structural_hash() {
      return false
    }
    let ca = tree.non_trivia_children(a)
    let cb = tree.non_trivia_children(b)
    if ca.length() != cb.length() {
      return false
    }
    if ca.is_empty() {
      let sa = na.span()
      let sb = nb.span()
      if !tree.source_slice(sa).equal(tree.source_slice(sb)) {
        return false
      }
    } else {
      for i = 0; i < ca.length(); i = i + 1 {
        if tree.node(ca[i]).field_id() != tree.node(cb[i]).field_id() {
          return false
        }
        stack.push((ca[i], cb[i]))
      }
    }
  }
  true
}
