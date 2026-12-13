///|
/// One patch rejected by a conservation gate.
pub(all) struct RejectedPatch {
  patch : TextPatch
  tier : @tx.RejectTier
  reason : String
}

///|
/// Result of a Tier 1 syntax-conservation bisect.
pub(all) struct Tier1BisectResult {
  accepted : Array[TextPatch]
  safe_bytes : Bytes
  safe_tree : @cst.CstTree
  rejected : Array[RejectedPatch]
  parse_count : Int32
}

///|
priv struct BisectState {
  source : Bytes
  baseline_errors : Int32
  committed : Array[TextPatch]
  mut committed_tree : @cst.CstTree
  rejected : Array[RejectedPatch]
  mut budget_left : Int32
  mut parse_count : Int32
}

///|
fn apply_patch_subset(
  source : Bytes,
  committed : Array[TextPatch],
  extra : Array[TextPatch],
) -> Bytes {
  let combined : Array[TextPatch] = Array()
  for patch in committed {
    combined.push(patch)
  }
  for patch in extra {
    combined.push(patch)
  }
  apply_disjoint_patches(source, combined)
}

///|
fn[F : @cst.FrontendAdapter] bisect_try(
  fe : F,
  state : BisectState,
  extra : Array[TextPatch],
) -> (@cst.CstTree?, Bool) {
  if state.budget_left <= 0 {
    return (None, false)
  }
  state.budget_left = state.budget_left - 1
  state.parse_count = state.parse_count + 1
  let candidate = apply_patch_subset(state.source, state.committed, extra)
  let tree = @cst.FrontendAdapter::parse(fe, candidate) catch {
    _ => return (None, false)
  }
  (Some(tree), tree.error_count() <= state.baseline_errors)
}

///|
fn bisect_reject(
  state : BisectState,
  patch : TextPatch,
  tier : @tx.RejectTier,
  reason : String,
) -> Unit {
  state.rejected.push({ patch, tier, reason, })
}

///|
fn bisect_commit(state : BisectState, patches : Array[TextPatch]) -> Unit {
  for patch in patches {
    state.committed.push(patch)
  }
}

///|
fn[F : @cst.FrontendAdapter] bisect_recurse(
  fe : F,
  state : BisectState,
  pending : Array[TextPatch],
  known_failing : Bool,
) -> Unit {
  if pending.is_empty() {
    return
  }
  if state.budget_left <= 0 {
    for patch in pending {
      bisect_reject(
        state,
        patch,
        @tx.BudgetExceeded,
        "Tier 1 bisect budget exhausted",
      )
    }
    return
  }
  if pending.length() == 1 {
    let patch = pending[0]
    if known_failing {
      bisect_reject(state, patch, @tx.Tier1Syntax, "Introduced syntax errors")
    } else {
      let (tree, ok) = bisect_try(fe, state, pending)
      if ok {
        bisect_commit(state, pending)
        match tree {
          Some(value) => state.committed_tree = value
          None => ()
        }
      } else {
        bisect_reject(state, patch, @tx.Tier1Syntax, "Introduced syntax errors")
      }
    }
    return
  }
  let mid = pending.length() / 2
  let left = pending[:mid].to_owned()
  let right = pending[mid:].to_owned()
  let (tree, left_ok) = bisect_try(fe, state, left)
  if left_ok {
    bisect_commit(state, left)
    match tree {
      Some(value) => state.committed_tree = value
      None => ()
    }
    // `committed + right` is the previously-failing set.
    bisect_recurse(fe, state, right, true)
  } else {
    bisect_recurse(fe, state, left, true)
    if right.is_empty() {
      return
    }
    if state.budget_left <= 0 {
      for patch in right {
        bisect_reject(
          state,
          patch,
          @tx.BudgetExceeded,
          "Tier 1 bisect budget exhausted",
        )
      }
      return
    }
    let (right_tree, right_ok) = bisect_try(fe, state, right)
    if right_ok {
      bisect_commit(state, right)
      match right_tree {
        Some(value) => state.committed_tree = value
        None => ()
      }
    } else {
      bisect_recurse(fe, state, right, true)
    }
  }
}

///|
/// Tier 1 conservation delta-debugging: find a maximal subset of disjoint
/// patches whose application never increases the CST syntax error count.
pub fn[F : @cst.FrontendAdapter] bisect_safe_edits(
  fe : F,
  source : Bytes,
  tree : @cst.CstTree,
  patches : Array[TextPatch],
  baseline_errors : Int32,
  max_parses : Int32,
  assume_unsafe~ : Bool = true,
) -> Tier1BisectResult {
  if patches.is_empty() {
    return {
      accepted: [],
      safe_bytes: source,
      safe_tree: tree,
      rejected: [],
      parse_count: 0,
    }
  }
  let state : BisectState = {
    source,
    baseline_errors,
    committed: [],
    committed_tree: tree,
    rejected: [],
    budget_left: max_parses,
    parse_count: 0,
  }
  if assume_unsafe {
    bisect_recurse(fe, state, patches.copy(), true)
  } else {
    let (probe, ok) = bisect_try(fe, state, patches)
    if ok {
      bisect_commit(state, patches)
      match probe {
        Some(value) => state.committed_tree = value
        None => ()
      }
    } else {
      bisect_recurse(fe, state, patches.copy(), true)
    }
  }
  let accepted = state.committed.copy()
  accepted.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  let safe_bytes = apply_disjoint_patches(source, accepted)
  {
    accepted,
    safe_bytes,
    safe_tree: state.committed_tree,
    rejected: state.rejected,
    parse_count: state.parse_count,
  }
}
