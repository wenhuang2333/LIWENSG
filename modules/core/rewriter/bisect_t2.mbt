///|
/// A cross-file patch expressed in original byte coordinates, with both its
/// original and produced line ranges for diagnostic projection.
pub(all) struct GlobalPatch {
  path : String
  rule_id : String
  old_span : @cst.ByteSpan
  replacement : Bytes
  old_start_line : Int32
  old_end_line : Int32
  new_start_line : Int32
  new_end_line : Int32
  original_snippet : String
  attempted_snippet : String
}

///|
/// A patch rejected by the Tier 2 type oracle.
pub(all) struct RejectedGlobalPatch {
  patch : GlobalPatch
  tier : @tx.RejectTier
  reason : String
}

///|
/// Result of a Tier 2 type-conservation pass.
pub(all) struct Tier2Result {
  accepted : Array[GlobalPatch]
  rejected : Array[RejectedGlobalPatch]
  verified : Bool
  checks_used : Int32
  budget_exceeded : Bool
}

// ---------------------------------------------------------------------------
// Materialisation and projection
// ---------------------------------------------------------------------------

///|
/// Apply a subset of global patches to the base files, producing the staged
/// override map handed to the oracle.
pub fn materialize_files(
  base_files : Map[String, Bytes],
  patches : Array[GlobalPatch],
) -> Map[String, Bytes] {
  let grouped : Map[String, Array[GlobalPatch]] = Map([])
  for patch in patches {
    let bucket = match grouped.get(patch.path) {
      Some(existing) => existing
      None => {
        let created : Array[GlobalPatch] = Array()
        grouped.set(patch.path, created)
        created
      }
    }
    bucket.push(patch)
  }
  let out : Map[String, Bytes] = Map([])
  for path, base in base_files {
    match grouped.get(path) {
      Some(regions) => {
        regions.sort_by(fn(a, b) { a.old_span.start.compare(b.old_span.start) })
        let buffer = @buffer.Buffer::Buffer(capacity=base.length())
        let mut cursor : Int32 = 0
        for region in regions {
          if region.old_span.start < cursor {
            continue
          }
          if cursor < region.old_span.start {
            buffer.write_bytesview(
              base[cursor.to_int():region.old_span.start.to_int()],
            )
          }
          buffer.write_bytesview(region.replacement[:])
          cursor = region.old_span.end
        }
        if cursor < base.length() {
          buffer.write_bytesview(base[cursor.to_int():base.length().to_int()])
        }
        out.set(path, buffer.to_bytes())
      }
      None => out.set(path, base)
    }
  }
  out
}

///|
fn line_shift_patches(
  patches : Array[GlobalPatch],
) -> Array[@tx.LineShiftPatch] {
  let out : Array[@tx.LineShiftPatch] = Array()
  for patch in patches {
    out.push({
      path: patch.path,
      old_start_line: patch.old_start_line,
      old_end_line: patch.old_end_line,
      new_start_line: patch.new_start_line,
      new_end_line: patch.new_end_line,
    })
  }
  out
}

///|
fn partition_by_proximity(
  patches : Array[GlobalPatch],
  diagnostics : Array[@tx.SemanticDiagnostic],
  proximity_lines : Int32,
) -> (Array[GlobalPatch], Array[GlobalPatch]) {
  let direct : Array[GlobalPatch] = Array()
  let rest : Array[GlobalPatch] = Array()
  for patch in patches {
    let mut hit = false
    for diag in diagnostics {
      if diag.file == patch.path &&
        patch.new_start_line - proximity_lines <= diag.start_line &&
        diag.start_line <= patch.new_end_line + proximity_lines {
        hit = true
        break
      }
    }
    if hit {
      direct.push(patch)
    } else {
      rest.push(patch)
    }
  }
  (direct, rest)
}

///|
fn reason_for_patch(
  patch : GlobalPatch,
  diagnostics : Array[@tx.SemanticDiagnostic],
) -> String {
  let mut best : String? = None
  let mut best_distance = 0
  for diag in diagnostics {
    if diag.file != patch.path {
      continue
    }
    let distance = if diag.start_line < patch.new_start_line {
      patch.new_start_line - diag.start_line
    } else if diag.start_line > patch.new_end_line {
      diag.start_line - patch.new_end_line
    } else {
      0
    }
    let text = match diag.code {
      Some(code) => "[" + code + "] " + diag.message
      None => diag.message
    }
    match best {
      None => {
        best = Some(text)
        best_distance = distance
      }
      Some(_) =>
        if distance < best_distance {
          best = Some(text)
          best_distance = distance
        }
    }
  }
  match best {
    Some(value) => value
    None => "Type checking failed"
  }
}

// ---------------------------------------------------------------------------
// Diagnostic-guided bisection
// ---------------------------------------------------------------------------

///|
priv struct Tier2State {
  oracle : &@tx.SemanticOracle
  workspace_root : String
  base_files : Map[String, Bytes]
  mut baseline : Array[@tx.SemanticDiagnostic]
  committed : Array[GlobalPatch]
  rejected : Array[RejectedGlobalPatch]
  mut budget_left : Int32
  mut checks_used : Int32
  mut budget_exceeded : Bool
  deny_new_warnings : Bool
}

///|
fn tier2_check(
  state : Tier2State,
  subset : Array[GlobalPatch],
) -> (Array[@tx.SemanticDiagnostic], Bool) raise @tx.OracleError {
  state.budget_left = state.budget_left - 1
  state.checks_used = state.checks_used + 1
  let staged = materialize_files(state.base_files, subset)
  let diagnostics = state.oracle.check(state.workspace_root, staged)
  let fresh = @tx.diff_diagnostics_with_projection(
    state.baseline,
    diagnostics,
    line_shift_patches(subset),
    deny_new_warnings=state.deny_new_warnings,
  )
  (fresh, fresh.is_empty())
}

///|
fn combine_patches(
  committed : Array[GlobalPatch],
  extra : Array[GlobalPatch],
) -> Array[GlobalPatch] {
  let out : Array[GlobalPatch] = Array()
  for patch in committed {
    out.push(patch)
  }
  for patch in extra {
    out.push(patch)
  }
  out
}

///|
fn tier2_commit(state : Tier2State, patches : Array[GlobalPatch]) -> Unit {
  for patch in patches {
    state.committed.push(patch)
  }
}

///|
fn tier2_reject_rest(state : Tier2State, patches : Array[GlobalPatch]) -> Unit {
  state.budget_exceeded = true
  for patch in patches {
    state.rejected.push({
      patch,
      tier: @tx.BudgetExceeded,
      reason: "Tier 2 type-check budget exhausted",
    })
  }
}

///|
fn bisect_type_recurse(
  state : Tier2State,
  pending : Array[GlobalPatch],
) -> Unit raise @tx.OracleError {
  if pending.is_empty() {
    return
  }
  if state.budget_left <= 0 {
    tier2_reject_rest(state, pending)
    return
  }
  if pending.length() == 1 {
    let patch = pending[0]
    let subset = combine_patches(state.committed, pending)
    let (diagnostics, safe) = tier2_check(state, subset)
    if safe {
      tier2_commit(state, pending)
    } else {
      state.rejected.push({
        patch,
        tier: @tx.Tier2Type,
        reason: reason_for_patch(patch, diagnostics),
      })
    }
    return
  }
  let mid = pending.length() / 2
  let left = pending[:mid].to_owned()
  let right = pending[mid:].to_owned()
  let (left_diags, left_safe) = tier2_check(
    state,
    combine_patches(state.committed, left),
  )
  if left_safe {
    tier2_commit(state, left)
    bisect_type_recurse(state, right)
  } else {
    let _ = left_diags
    bisect_type_recurse(state, left)
    if right.is_empty() {
      return
    }
    if state.budget_left <= 0 {
      tier2_reject_rest(state, right)
      return
    }
    let (right_diags, right_safe) = tier2_check(
      state,
      combine_patches(state.committed, right),
    )
    if right_safe {
      tier2_commit(state, right)
    } else {
      let _ = right_diags
      bisect_type_recurse(state, right)
    }
  }
}

///|
/// Tier 2: use compiler diagnostics plus line-shift projection to isolate edits
/// that break type checking while preserving innocent neighbours.
pub fn run_tier2_type_guard(
  oracle : &@tx.SemanticOracle,
  workspace_root : String,
  base_files : Map[String, Bytes],
  global_patches : Array[GlobalPatch],
  config : @tx.TypeGuardConfig,
) -> Tier2Result raise @tx.OracleError {
  if !config.enabled || global_patches.is_empty() {
    return {
      accepted: global_patches.copy(),
      rejected: [],
      verified: false,
      checks_used: 0,
      budget_exceeded: false,
    }
  }
  let state : Tier2State = {
    oracle,
    workspace_root,
    base_files,
    baseline: [],
    committed: [],
    rejected: [],
    budget_left: config.max_type_checks,
    checks_used: 0,
    budget_exceeded: false,
    deny_new_warnings: config.deny_new_warnings,
  }
  if state.budget_left <= 0 {
    tier2_reject_rest(state, global_patches)
    return {
      accepted: [],
      rejected: state.rejected,
      verified: false,
      checks_used: 0,
      budget_exceeded: true,
    }
  }
  // Step 1: baseline diagnostics.
  state.budget_left = state.budget_left - 1
  state.checks_used = state.checks_used + 1
  let baseline = oracle.check(workspace_root, Map([]))
  state.baseline = baseline
  // Step 2: whole-batch verification.
  if state.budget_left <= 0 {
    tier2_reject_rest(state, global_patches)
    return {
      accepted: [],
      rejected: state.rejected,
      verified: false,
      checks_used: state.checks_used,
      budget_exceeded: true,
    }
  }
  let staged_all = materialize_files(base_files, global_patches)
  state.budget_left = state.budget_left - 1
  state.checks_used = state.checks_used + 1
  let after = oracle.check(workspace_root, staged_all)
  let fresh = @tx.diff_diagnostics_with_projection(
    baseline,
    after,
    line_shift_patches(global_patches),
    deny_new_warnings=config.deny_new_warnings,
  )
  if fresh.is_empty() {
    return {
      accepted: global_patches.copy(),
      rejected: [],
      verified: true,
      checks_used: state.checks_used,
      budget_exceeded: false,
    }
  }
  // Step 3: diagnostic back-projection.
  let (direct, rest) = partition_by_proximity(
    global_patches,
    fresh,
    config.proximity_lines,
  )
  // Step 4: one-shot verify the non-suspect set.
  if !direct.is_empty() && state.budget_left > 0 {
    let rest_safe = tier2_check(state, rest)
    if rest_safe.1 {
      if direct.length() == 1 {
        state.rejected.push({
          patch: direct[0],
          tier: @tx.Tier2Type,
          reason: reason_for_patch(direct[0], fresh),
        })
        return {
          accepted: rest,
          rejected: state.rejected,
          verified: true,
          checks_used: state.checks_used,
          budget_exceeded: false,
        }
      }
      tier2_commit(state, rest)
      bisect_type_recurse(state, direct)
      return {
        accepted: state.committed.copy(),
        rejected: state.rejected,
        verified: !state.budget_exceeded,
        checks_used: state.checks_used,
        budget_exceeded: state.budget_exceeded,
      }
    }
  }
  // Step 5: indirect propagation fallback.
  bisect_type_recurse(state, global_patches.copy())
  {
    accepted: state.committed.copy(),
    rejected: state.rejected,
    verified: !state.budget_exceeded,
    checks_used: state.checks_used,
    budget_exceeded: state.budget_exceeded,
  }
}
