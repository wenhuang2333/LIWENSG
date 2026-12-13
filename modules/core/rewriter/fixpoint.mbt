///|
/// Fixpoint loop policy.
#derive(Eq, @debug.Debug)
pub(all) struct FixpointConfig {
  max_iterations : Int32
  max_growth_ratio : Double
  min_growth_slack : Int32
  enforce_syntax_guard : Bool
  max_bisect_parses : Int32
  enable_incremental : Bool
}

///|
pub fn FixpointConfig::default() -> FixpointConfig {
  {
    max_iterations: 16,
    max_growth_ratio: 3.0,
    min_growth_slack: 4096,
    enforce_syntax_guard: true,
    max_bisect_parses: 32,
    enable_incremental: true,
  }
}

///|
/// Why the fixpoint loop stopped.
#derive(Eq, @debug.Debug)
pub(all) enum FixpointStopReason {
  Converged
  MaxIterationsReached(Int32)
  CycleDetected(iter~ : Int32, hash~ : UInt64)
  GrowthLimitExceeded(size~ : Int32, limit~ : Int32)
}

///|
pub impl Show for FixpointStopReason with fn output(self, logger) {
  match self {
    Converged => logger.write_string("converged")
    MaxIterationsReached(count) =>
      logger.write_string("max iterations reached (" + count.to_string() + ")")
    CycleDetected(iter~, hash~) =>
      logger.write_string(
        "cycle detected at iteration " +
        iter.to_string() +
        " (hash " +
        @hash.to_hex16(hash) +
        ")",
      )
    GrowthLimitExceeded(size~, limit~) =>
      logger.write_string(
        "growth limit exceeded: " + size.to_string() + " > " + limit.to_string(),
      )
  }
}

///|
/// Per-iteration telemetry.
pub(all) struct IterationTrace {
  iter : Int32
  applied_count : Int32
  rejected_count : Int32
  used_incremental : Bool
  dirty_span_count : Int32
  parse_count : Int32
}

///|
/// One edit accepted into the final output.
pub(all) struct AppliedEditInfo {
  rule_id : String
  span : @cst.ByteSpan
  node_id : Int32
  iteration : Int32
}

///|
/// Result of a single-file rewrite.
pub(all) struct RewriteOutcome {
  changed : Bool
  before_hash : String
  output_bytes : Bytes
  output_hash : String
  baseline_errors : Int32
  final_errors : Int32
  iterations : Int32
  used_incremental : Bool
  stop_reason : FixpointStopReason
  applied_edits : Array[AppliedEditInfo]
  rejected_edits : Array[@tx.RejectedEditInfo]
  iteration_traces : Array[IterationTrace]
  final_patches : Array[TextPatch]
}

///|
/// Anti-livelock signature for a rejected candidate.
#valtype
#derive(Eq, Hash)
priv struct RejectSig {
  rule_id_hash : UInt64
  node_hash : UInt64
  context_hash : UInt64
}

///|
priv struct RuleInfo {
  priority : Int32
  template : String
  transforms : Map[String, @rule.TransformOp]
}

///|
fn reject_signature(
  rule_id : String,
  node_hash : UInt64,
  context_hash : UInt64,
) -> RejectSig {
  {
    rule_id_hash: @hash.xxh64(@utf8.encode(rule_id)[:]),
    node_hash,
    context_hash,
  }
}

///|
fn context_hash_of(tree : @cst.CstTree, node : Int32) -> UInt64 {
  let parent = tree.node(node).parent_id()
  if parent == @cst.NO_NODE {
    0UL
  } else {
    let parent_node = tree.node(parent)
    parent_node.structural_hash() ^
    @hash.rotl64(parent_node.field_id().to_uint64(), 13)
  }
}

///|
fn candidates_from_matches(
  matches : Array[@matcher.RuleMatch],
  tree : @cst.CstTree,
  infos : Map[String, RuleInfo],
  blacklist : Map[RejectSig, Bool],
) -> Array[CandidateEdit] {
  let out : Array[CandidateEdit] = Array()
  let seen : Map[String, Bool] = Map([])
  for m in matches {
    let info = match infos.get(m.rule_id) {
      Some(value) => value
      None => continue
    }
    let key = m.rule_id + "|" + m.node.to_string()
    if seen.contains(key) {
      continue
    }
    seen.set(key, true)
    let node_hash = tree.node(m.node).structural_hash()
    let context_hash = context_hash_of(tree, m.node)
    let sig = reject_signature(m.rule_id, node_hash, context_hash)
    if blacklist.contains(sig) {
      continue
    }
    out.push({
      rule_id: m.rule_id,
      rule_priority: info.priority,
      node_id: m.node,
      span: m.span,
      node_hash,
      context_hash,
      template: info.template,
      transforms: info.transforms,
      captures: m.captures,
    })
  }
  out
}

///|
fn accepted_new_spans(accepted : Array[TextPatch]) -> Array[@cst.ByteSpan] {
  let sorted = accepted.copy()
  sorted.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  let out : Array[@cst.ByteSpan] = Array()
  let mut delta : Int32 = 0
  for patch in sorted {
    let start = patch.span.start + delta
    let stop = start + patch.replacement.length()
    out.push(@cst.ByteSpan::new(start, stop))
    delta = delta + (patch.replacement.length() - patch.span.length())
  }
  out
}

///|
fn patches_to_edit_deltas(patches : Array[TextPatch]) -> Array[@cst.EditDelta] {
  let sorted = patches.copy()
  sorted.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  let out : Array[@cst.EditDelta] = Array()
  for patch in sorted {
    out.push(
      @cst.EditDelta::new(
        patch.span.start,
        patch.span.end,
        patch.span.start + patch.replacement.length(),
        patch.replacement[:],
      ),
    )
  }
  out
}

///|
fn to_rejected_info(
  patch : TextPatch,
  tier : @tx.RejectTier,
  reason : String,
  bytes : Bytes,
) -> @tx.RejectedEditInfo {
  let line_index = @cst.LineIndex::from_bytes(bytes)
  let (start_line, _) = line_index.byte_to_utf16_pos(patch.span.start)
  let (end_line, _) = line_index.byte_to_utf16_pos(patch.span.end)
  {
    rule_id: patch.rule_id,
    tier,
    span: patch.span,
    start_line,
    end_line,
    original_snippet: @utf8.decode_lossy(
      bytes[patch.span.start.to_int():patch.span.end.to_int()],
    ),
    attempted_snippet: @utf8.decode_lossy(patch.replacement[:]),
    reason,
  }
}

///|
fn merge_dirty(
  changed : Array[@cst.ByteSpan],
  newly_applied : Array[@cst.ByteSpan],
  translated_deferred : Array[@cst.ByteSpan],
) -> Array[@cst.ByteSpan] {
  let all : Array[@cst.ByteSpan] = Array()
  for span in changed {
    all.push(span)
  }
  for span in newly_applied {
    all.push(span)
  }
  for span in translated_deferred {
    all.push(span)
  }
  @cst.merge_overlapping_spans(all)
}

///|
/// Incremental safe fixpoint rewriting of one source buffer.
pub fn[F : @cst.FrontendAdapter] rewrite_fixpoint(
  fe : F,
  initial_bytes : Bytes,
  rules : Array[@matcher.CompiledRule],
  config : FixpointConfig,
) -> RewriteOutcome raise @cst.ParseAdapterError {
  let mut session = if config.enable_incremental && config.max_iterations > 1 {
    @cst.FrontendAdapter::open_incremental_session(fe, initial_bytes) catch {
      _ => None
    }
  } else {
    None
  }
  let mut tree = match session {
    Some(sess) => @cst.IncrementalSession::current_tree(sess)
    None => @cst.FrontendAdapter::parse(fe, initial_bytes)
  }
  let baseline_errors = tree.error_count()
  let mut current_bytes = initial_bytes
  let initial_len = initial_bytes.length()
  let ratio_limit = (initial_len.to_double() * config.max_growth_ratio).to_int()
  let slack_limit = initial_len + config.min_growth_slack
  let size_limit = if ratio_limit > slack_limit {
    ratio_limit
  } else {
    slack_limit
  }
  let seen : Map[UInt64, Bool] = Map([])
  seen.set(@hash.xxh64(initial_bytes[:]), true)
  let blacklist : Map[RejectSig, Bool] = Map([])
  let infos : Map[String, RuleInfo] = Map([])
  let mut priority = 0
  for rule in rules {
    match rule.config.fix {
      Some(template) => {
        infos.set(rule.config.id, {
          priority,
          template,
          transforms: rule.config.transform,
        })
        priority = priority + 1
      }
      None => ()
    }
  }
  let applied_edits : Array[AppliedEditInfo] = Array()
  let rejected_edits : Array[@tx.RejectedEditInfo] = Array()
  let traces : Array[IterationTrace] = Array()
  let mut final_patches : Array[TextPatch] = Array()
  let mut dirty : Array[@cst.ByteSpan]? = None
  let mut stop_reason : FixpointStopReason = Converged
  let mut applied_rounds : Int32 = 0
  let mut used_incremental = false
  let mut iter : Int32 = 0
  while iter < config.max_iterations {
    let matches = match dirty {
      None => @matcher.match_all_rules(tree, rules)
      Some(spans) => @matcher.match_rules_scoped(tree, rules, spans)
    }
    let candidates = candidates_from_matches(matches, tree, infos, blacklist)
    if candidates.is_empty() {
      stop_reason = Converged
      break
    }
    let (top_patches, deferred) = resolve_and_compose(
      current_bytes, tree, candidates,
    )
    if top_patches.is_empty() {
      stop_reason = Converged
      break
    }
    let next_bytes = apply_disjoint_patches(current_bytes, top_patches)
    if next_bytes == current_bytes {
      stop_reason = Converged
      break
    }
    if next_bytes.length() > size_limit {
      stop_reason = GrowthLimitExceeded(
        size=next_bytes.length(),
        limit=size_limit,
      )
      break
    }
    let next_hash = @hash.xxh64(next_bytes[:])
    if seen.contains(next_hash) {
      stop_reason = CycleDetected(iter~, hash=next_hash)
      break
    }
    // Tier 1 conservation gate.
    let mut accepted : Array[TextPatch] = Array()
    let mut safe_bytes = next_bytes
    let mut safe_tree = tree
    let mut round_rejected : Array[RejectedPatch] = Array()
    let mut round_parses : Int32 = 0
    // Fast path: a live incremental session can both produce the candidate
    // tree and act as the syntax probe, so the common all-safe round needs a
    // single incremental reparse instead of a redundant full parse.
    let mut precomputed : @cst.IncrementalParseResult? = None
    let mut speculative_rejected = false
    match session {
      Some(sess) => {
        let trial = @cst.IncrementalSession::apply_edits_and_reparse(
          sess,
          patches_to_edit_deltas(top_patches),
          next_bytes,
        )
        round_parses = round_parses + 1
        if !config.enforce_syntax_guard ||
          trial.tree.error_count() <= baseline_errors {
          accepted = top_patches
          safe_bytes = next_bytes
          safe_tree = trial.tree
          precomputed = Some(trial)
        } else {
          // The speculative batch is unsafe. Rewind the session to the
          // round's base bytes before the standalone bisection path runs.
          speculative_rejected = true
          session = @cst.FrontendAdapter::open_incremental_session(
            fe, current_bytes,
          ) catch {
            _ => None
          }
        }
      }
      None => ()
    }
    if accepted.is_empty() {
      let mut go_bisect = speculative_rejected
      if config.enforce_syntax_guard {
        if !speculative_rejected {
          let probe = @cst.FrontendAdapter::parse(fe, next_bytes)
          round_parses = round_parses + 1
          if probe.error_count() <= baseline_errors {
            accepted = top_patches
            safe_bytes = next_bytes
            safe_tree = probe
          } else {
            go_bisect = true
          }
        }
      } else {
        accepted = top_patches
        safe_bytes = next_bytes
        safe_tree = @cst.FrontendAdapter::parse(fe, next_bytes)
        round_parses = round_parses + 1
      }
      if accepted.is_empty() && go_bisect {
        let bisected = bisect_safe_edits(
          fe,
          current_bytes,
          tree,
          top_patches,
          baseline_errors,
          config.max_bisect_parses,
          assume_unsafe=true,
        )
        round_parses = round_parses + bisected.parse_count
        accepted = bisected.accepted
        safe_bytes = bisected.safe_bytes
        safe_tree = bisected.safe_tree
        round_rejected = bisected.rejected
      }
    }
    // Register rejected edits and blacklist their signatures.
    for rejected in round_rejected {
      blacklist.set(
        reject_signature(
          rejected.patch.rule_id,
          rejected.patch.node_hash,
          rejected.patch.context_hash,
        ),
        true,
      )
      rejected_edits.push(
        to_rejected_info(
          rejected.patch,
          rejected.tier,
          rejected.reason,
          current_bytes,
        ),
      )
    }
    if accepted.is_empty() {
      traces.push({
        iter,
        applied_count: 0,
        rejected_count: round_rejected.length().to_int(),
        used_incremental: false,
        dirty_span_count: deferred.length().to_int(),
        parse_count: round_parses,
      })
      if deferred.is_empty() {
        stop_reason = Converged
        break
      }
      let deferred_spans : Array[@cst.ByteSpan] = Array()
      for edit in deferred {
        deferred_spans.push(edit.span)
      }
      dirty = Some(@cst.merge_overlapping_spans(deferred_spans))
      iter = iter + 1
      continue
    }
    let safe_hash = @hash.xxh64(safe_bytes[:])
    if safe_hash != next_hash && seen.contains(safe_hash) {
      stop_reason = CycleDetected(iter~, hash=safe_hash)
      break
    }
    seen.set(safe_hash, true)
    let new_spans = accepted_new_spans(accepted)
    let deferred_spans : Array[@cst.ByteSpan] = Array()
    for edit in deferred {
      deferred_spans.push(edit.span)
    }
    let translated_deferred = translate_spans_across_patches(
      deferred_spans, accepted,
    )
    // Commit the accepted subset to the incremental session (never the
    // speculative whole batch that bisection rejected).
    let mut next_tree = safe_tree
    let mut changed_ranges : Array[@cst.ByteSpan] = Array()
    let mut used_inc = false
    match precomputed {
      Some(result) => {
        next_tree = result.tree
        changed_ranges = result.changed_ranges
        used_inc = result.used_incremental
      }
      None =>
        match session {
          Some(sess) => {
            let result = @cst.IncrementalSession::apply_edits_and_reparse(
              sess,
              patches_to_edit_deltas(accepted),
              safe_bytes,
            )
            next_tree = result.tree
            changed_ranges = result.changed_ranges
            used_inc = result.used_incremental
          }
          None => ()
        }
    }
    used_incremental = used_incremental || used_inc
    dirty = Some(merge_dirty(changed_ranges, new_spans, translated_deferred))
    for patch in accepted {
      applied_edits.push({
        rule_id: patch.rule_id,
        span: patch.span,
        node_id: patch.node_id,
        iteration: iter,
      })
    }
    final_patches = accepted_new_spans_to_patches(accepted)
    traces.push({
      iter,
      applied_count: accepted.length().to_int(),
      rejected_count: round_rejected.length().to_int(),
      used_incremental: used_inc,
      dirty_span_count: match dirty {
        Some(spans) => spans.length().to_int()
        None => 0
      },
      parse_count: round_parses,
    })
    current_bytes = safe_bytes
    tree = next_tree
    applied_rounds = applied_rounds + 1
    iter = iter + 1
  }
  if iter >= config.max_iterations && applied_rounds == config.max_iterations {
    stop_reason = MaxIterationsReached(applied_rounds)
  }
  let before_hash = @hash.to_hex16(@hash.xxh64(initial_bytes[:]))
  let output_hash = @hash.to_hex16(@hash.xxh64(current_bytes[:]))
  {
    changed: current_bytes != initial_bytes,
    before_hash,
    output_bytes: current_bytes,
    output_hash,
    baseline_errors,
    final_errors: tree.error_count(),
    iterations: applied_rounds,
    used_incremental,
    stop_reason,
    applied_edits,
    rejected_edits,
    iteration_traces: traces,
    final_patches,
  }
}

///|
fn accepted_new_spans_to_patches(
  accepted : Array[TextPatch],
) -> Array[TextPatch] {
  let sorted = accepted.copy()
  sorted.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  let out : Array[TextPatch] = Array()
  let mut delta : Int32 = 0
  for patch in sorted {
    let start = patch.span.start + delta
    out.push({
      rule_id: patch.rule_id,
      span: @cst.ByteSpan::new(start, start + patch.replacement.length()),
      replacement: patch.replacement,
      node_id: patch.node_id,
      node_hash: patch.node_hash,
      context_hash: patch.context_hash,
    })
    delta = delta + (patch.replacement.length() - patch.span.length())
  }
  out
}
