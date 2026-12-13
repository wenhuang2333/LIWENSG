///|
/// True when `span` intersects any merged dirty span (binary search).
fn span_hits_dirty(span : @cst.ByteSpan, dirty : Array[@cst.ByteSpan]) -> Bool {
  let n = dirty.length()
  if n == 0 {
    return false
  }
  // Lower bound by start.
  let mut lo = 0
  let mut hi = n
  while lo < hi {
    let mid = (lo + hi) / 2
    if dirty[mid].start < span.start {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let check = fn(d : @cst.ByteSpan) -> Bool {
    if d.start == d.end {
      span.start <= d.start && d.start <= span.end
    } else {
      span.start < d.end && d.start < span.end
    }
  }
  if lo < n && check(dirty[lo]) {
    return true
  }
  if lo > 0 && check(dirty[lo - 1]) {
    return true
  }
  false
}

///|
fn dirty_coverage(spans : Array[@cst.ByteSpan]) -> Int32 {
  let mut total = 0
  for span in spans {
    total = total + (span.end - span.start).to_int()
  }
  total
}

///|
fn add_subtree_ids(
  tree : @cst.CstTree,
  start : Int32,
  set : Map[Int32, Bool],
) -> Unit {
  let end = tree.node(start).subtree_end
  let mut i = start
  while i < end {
    set.set(i, true)
    i = i + 1
  }
}

///|
/// Compute the exact set of candidate node ids whose match result may change
/// after the given dirty spans.
pub fn scoped_candidate_ids(
  tree : @cst.CstTree,
  rules : Array[CompiledRule],
  dirty_spans : Array[@cst.ByteSpan],
) -> Array[Int32] {
  let dirty = @cst.merge_overlapping_spans(dirty_spans)
  let affected : Map[Int32, Bool] = Map([])
  // 1. Span intersection: covers nodes inside, across and enclosing dirty
  //    ranges (including every ancestor).
  let n = tree.node_count()
  let mut i : Int32 = 0
  while i < n {
    if span_hits_dirty(tree.node(i).span(), dirty) {
      affected.set(i, true)
    }
    i = i + 1
  }
  // 2. `Inside`: descendants of any affected node may flip too.
  let mut uses_inside = false
  let mut uses_sibling = false
  let mut sibling_unbounded = false
  for rule in rules {
    let fp = rule.footprint
    if fp.uses_inside {
      uses_inside = true
    }
    if fp.uses_sibling {
      uses_sibling = true
      if fp.sibling_unbounded {
        sibling_unbounded = true
      }
    }
  }
  if uses_inside {
    let seeds : Array[Int32] = Array()
    for id in affected.keys() {
      seeds.push(id)
    }
    for id in seeds {
      add_subtree_ids(tree, id, affected)
    }
  }
  // 3. Sibling propagation.
  if uses_sibling {
    let seeds : Array[Int32] = Array()
    for id in affected.keys() {
      seeds.push(id)
    }
    for id in seeds {
      if sibling_unbounded {
        let parent = tree.node(id).parent_id()
        if parent != @cst.NO_NODE {
          for kid in tree.non_trivia_children(parent) {
            affected.set(kid, true)
          }
        }
      }
      match effective_prev(tree, id) {
        Some(sib) => affected.set(sib, true)
        None => ()
      }
      match effective_next(tree, id) {
        Some(sib) => affected.set(sib, true)
        None => ()
      }
    }
  }
  let out : Array[Int32] = Array()
  for id in affected.keys() {
    out.push(id)
  }
  out.sort()
  out
}

///|
/// Dirty-range scoped matching. Falls back to a full scan when the dirty
/// ranges cover more than 45% of the source.
pub fn match_rules_scoped(
  tree : @cst.CstTree,
  rules : Array[CompiledRule],
  dirty_spans : Array[@cst.ByteSpan],
  budget_steps~ : Int32 = 10_000,
) -> Array[RuleMatch] {
  let dirty = @cst.merge_overlapping_spans(dirty_spans)
  let covered = dirty_coverage(dirty)
  let source_len = tree.source().length().to_int()
  if source_len == 0 || covered * 100 > source_len * 45 {
    return match_all_rules(tree, rules, budget_steps~)
  }
  let candidates = scoped_candidate_ids(tree, rules, dirty)
  let out : Array[RuleMatch] = Array()
  for rule in rules {
    if rule.unmatchable {
      continue
    }
    for node in candidates {
      match run_rule_at(rule, tree, node, budget_steps) {
        Some(m) => out.push(m)
        None => ()
      }
    }
  }
  out
}
