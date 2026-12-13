///|
/// A structural candidate edit produced by one successful rule match.
pub(all) struct CandidateEdit {
  rule_id : String
  rule_priority : Int32
  node_id : Int32
  span : @cst.ByteSpan
  node_hash : UInt64
  context_hash : UInt64
  template : String
  transforms : Map[String, @rule.TransformOp]
  captures : Map[String, @matcher.Capture]
}

///|
/// A fully-composed, top-level, disjoint byte replacement.
pub(all) struct TextPatch {
  rule_id : String
  span : @cst.ByteSpan
  replacement : Bytes
  node_id : Int32
  node_hash : UInt64
  context_hash : UInt64
}

///|
pub fn TextPatch::length(self : TextPatch) -> Int32 {
  self.replacement.length()
}

///|
/// Strict three-key total order: start ASC, end DESC, node_id ASC.
pub fn compare_candidate_edits(a : CandidateEdit, b : CandidateEdit) -> Int32 {
  if a.span.start != b.span.start {
    return a.span.start.compare(b.span.start)
  }
  if a.span.end != b.span.end {
    return b.span.end.compare(a.span.end)
  }
  if a.node_id != b.node_id {
    return a.node_id.compare(b.node_id)
  }
  a.rule_priority.compare(b.rule_priority)
}

///|
/// Find the smallest capture variable whose span contains (or, when `exact`,
/// equals) the given span.
pub fn find_capture_var(
  edit : CandidateEdit,
  span : @cst.ByteSpan,
  tree : @cst.CstTree,
  exact : Bool,
) -> String? {
  let mut best : String? = None
  let mut best_len = 0
  for name, capture in edit.captures {
    match capture_span(capture, tree) {
      Some(cap_span) => {
        let ok = if exact {
          cap_span.start == span.start && cap_span.end == span.end
        } else {
          cap_span.start <= span.start && span.end <= cap_span.end
        }
        if ok {
          let len = cap_span.end - cap_span.start
          match best {
            None => {
              best = Some(name)
              best_len = len
            }
            Some(_) =>
              if len < best_len {
                best = Some(name)
                best_len = len
              }
          }
        }
      }
      None => ()
    }
  }
  best
}

///|
priv struct ForestEntry {
  edit : CandidateEdit
  children : Array[Int32]
}

///|
/// Build the interval containment forest. Returns entries, root indices and
/// candidate edits that must be deferred to the next fixpoint round.
fn build_containment_forest(
  candidates : Array[CandidateEdit],
  tree : @cst.CstTree,
) -> (Array[ForestEntry], Array[Int32], Array[CandidateEdit]) {
  let sorted = candidates.copy()
  sorted.sort_by(compare_candidate_edits)
  let entries : Array[ForestEntry] = Array()
  for edit in sorted {
    entries.push({ edit, children: [], })
  }
  let roots : Array[Int32] = Array()
  let deferred : Array[CandidateEdit] = Array()
  let stack : Array[Int32] = Array()
  let mut index = 0
  while index < sorted.length() {
    let current = entries[index].edit
    let mut placed = false
    while !stack.is_empty() {
      let parent_index = stack[stack.length() - 1]
      let parent = entries[parent_index].edit
      if parent.span.end <= current.span.start {
        let _ = stack.pop()
        continue
      }
      let same_span = parent.span.start == current.span.start &&
        parent.span.end == current.span.end
      if same_span {
        if tree.is_ancestor(parent.node_id, current.node_id) &&
          find_capture_var(parent, current.span, tree, true) is Some(_) {
          entries[parent_index].children.push(index)
          stack.push(index)
          placed = true
        } else {
          deferred.push(current)
        }
        break
      }
      let contained = parent.span.start <= current.span.start &&
        current.span.end <= parent.span.end
      if contained {
        if find_capture_var(parent, current.span, tree, false) is Some(_) {
          entries[parent_index].children.push(index)
          stack.push(index)
          placed = true
        } else {
          deferred.push(current)
        }
        break
      }
      let partial = parent.span.start < current.span.start &&
        current.span.start < parent.span.end &&
        parent.span.end < current.span.end
      if partial {
        deferred.push(current)
        break
      }
      // Fallback: geometry is incompatible with the active ancestor.
      deferred.push(current)
      break
    }
    if !placed && stack.is_empty() {
      roots.push(index)
      stack.push(index)
    }
    index = index + 1
  }
  (entries, roots, deferred)
}
