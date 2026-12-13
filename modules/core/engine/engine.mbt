///|
/// One successful search hit.
pub(all) struct MatchResult {
  rule_id : String
  severity : @rule.Severity
  message : String
  node : Int32
  span : @cst.ByteSpan
  captures : Map[String, @matcher.Capture]
  text : String
}

///|
/// One failed rule self-test case.
pub(all) struct VerificationFailure {
  case_index : Int32
  valid_case : Bool
  reason : String
}

///|
/// Result of running a rule's embedded test cases.
pub(all) struct VerificationReport {
  rule_id : String
  passed : Bool
  failures : Array[VerificationFailure]
}

///|
/// The high-level facade. Frontends are registered once and reused.
pub struct Engine {
  frontends : Map[@cst.LangId, &@cst.FrontendAdapter]
  extensions : Array[(String, @cst.LangId)]
}

///|
pub fn Engine::new() -> Engine {
  { frontends: Map([]), extensions: Array() }
}

///|
pub fn Engine::register_frontend(
  self : Engine,
  frontend : &@cst.FrontendAdapter,
) -> Unit {
  let lang = @cst.FrontendAdapter::lang_id(frontend)
  self.frontends.set(lang, frontend)
  let exts = @cst.FrontendAdapter::extensions(frontend)
  for ext in exts {
    let mut known = false
    for entry in self.extensions {
      if entry.0 == ext && entry.1 == lang {
        known = true
        break
      }
    }
    if !known {
      self.extensions.push((ext, lang))
    }
  }
}

///|
pub fn Engine::has_language(self : Engine, lang : @cst.LangId) -> Bool {
  self.frontends.contains(lang)
}

///|
pub fn Engine::supports_incremental(
  self : Engine,
  lang : @cst.LangId,
) -> Bool {
  match self.frontends.get(lang) {
    Some(frontend) => {
      let session = @cst.FrontendAdapter::open_incremental_session(
        frontend,
        b"",
      ) catch {
        _ => return false
      }
      match session {
        Some(_) => true
        None => false
      }
    }
    None => false
  }
}

///|
pub fn Engine::detect_language(
  self : Engine,
  file_path : StringView,
) -> @cst.LangId? {
  for entry in self.extensions {
    if file_path.has_suffix(entry.0) {
      return Some(entry.1)
    }
  }
  None
}

///|
fn Engine::frontend_of(
  self : Engine,
  lang : @cst.LangId,
) -> &@cst.FrontendAdapter raise SgError {
  match self.frontends.get(lang) {
    Some(frontend) => frontend
    None => raise SgError::UnsupportedLanguage(lang.name())
  }
}

///|
pub fn Engine::compile_pattern(
  self : Engine,
  lang~ : @cst.LangId,
  pattern~ : String,
  strictness? : @rule.MatchStrictness = @rule.MatchStrictness::Smart,
  rewrite? : String,
) -> @matcher.CompiledRule raise SgError {
  let spec = @rule.PatternSpec::new(pattern, strictness=strictness)
  // Ad-hoc patterns get a stable, content-derived id so several patterns can
  // coexist in one rule set without their fixpoint templates colliding.
  let seed = pattern +
    "\u{0}" +
    (match rewrite {
      Some(text) => text
      None => ""
    })
  let hex = @hash.to_hex16(@hash.xxh64(@utf8.encode(seed)[:]))
  let id = "adhoc-pattern-" + hex[0:8].to_owned()
  let base = @rule.RuleConfig::new(
    id,
    lang,
    @rule.RuleNode::Pattern(spec),
  )
  let config = { ..base, fix: rewrite }
  self.compile_rule(config)
}

///|
pub fn Engine::compile_rule(
  self : Engine,
  config : @rule.RuleConfig,
) -> @matcher.CompiledRule raise SgError {
  let frontend = self.frontend_of(config.language)
  @matcher.compile_rule(frontend, config) catch {
    err =>
      raise SgError::InvalidRuleSchema(
        path="<inline>",
        detail=Show::to_string(err),
      )
  }
}

///|
pub fn Engine::compile_rule_json(
  self : Engine,
  text : StringView,
) -> @matcher.CompiledRule raise SgError {
  let config = @rule.parse_rule_json(text) catch {
    err =>
      raise SgError::InvalidRuleSchema(
        path="<json>",
        detail=Show::to_string(err),
      )
  }
  self.compile_rule(config)
}

///|
pub fn Engine::parse(
  self : Engine,
  lang~ : @cst.LangId,
  source~ : Bytes,
) -> @cst.CstTree raise SgError {
  let frontend = self.frontend_of(lang)
  @cst.FrontendAdapter::parse(frontend, source) catch {
    err => raise SgError::ParseFailed(lang~, detail=Show::to_string(err))
  }
}

///|
/// Parse a fragment using the frontend's context-aware fragment parser. When a
/// frontend does not implement fragment parsing the fragment is parsed as a
/// complete source file instead.
pub fn Engine::parse_fragment(
  self : Engine,
  lang~ : @cst.LangId,
  source~ : Bytes,
  hint? : @cst.FragmentHint = @cst.FragmentHint::Expr,
) -> @cst.CstTree raise SgError {
  let frontend = self.frontend_of(lang)
  match @cst.FrontendAdapter::parse_fragment(frontend, source, hint) {
    Some(tree) => tree
    None =>
      @cst.FrontendAdapter::parse(frontend, source) catch {
        err => raise SgError::ParseFailed(lang~, detail=Show::to_string(err))
      }
  }
}

///|
pub fn Engine::search_tree(
  _self : Engine,
  tree : @cst.CstTree,
  rules : ArrayView[@matcher.CompiledRule],
  budget? : @matcher.MatchBudget,
) -> Array[MatchResult] {
  let steps = match budget {
    Some(value) => value.steps_left
    None => 10_000
  }
  let matches = @matcher.match_all_rules(tree, rules.to_owned(), budget_steps=steps)
  let out : Array[MatchResult] = Array()
  for m in matches {
    out.push({
      rule_id: m.rule_id,
      severity: m.severity,
      message: m.message,
      node: m.node,
      span: m.span,
      captures: m.captures,
      text: tree.node_text(m.node),
    })
  }
  out
}

///|
pub fn Engine::search_bytes(
  self : Engine,
  lang~ : @cst.LangId,
  source~ : Bytes,
  rules~ : ArrayView[@matcher.CompiledRule],
) -> Array[MatchResult] raise SgError {
  let tree = self.parse(lang~, source~)
  self.search_tree(tree, rules)
}

///|
fn filter_trivia_dump(text : String) -> String {
  let out = StringBuilder()
  let n = text.length()
  let mut start = 0
  let mut i = 0
  while i <= n {
    if i == n || text.get_char(i).unwrap() == '\n' {
      let line = text[start:i].to_owned()
      if !line.contains("TRIVIA") {
        out.write_string(line)
        out.write_string("\n")
      }
      start = i + 1
    }
    i = i + 1
  }
  out.to_string()
}

///|
pub fn Engine::dump_cst(
  self : Engine,
  lang~ : @cst.LangId,
  source~ : Bytes,
  is_expr? : Bool = false,
  include_trivia? : Bool = false,
) -> String raise SgError {
  let frontend = self.frontend_of(lang)
  let tree = if is_expr {
    match @cst.FrontendAdapter::parse_fragment(
      frontend,
      source,
      @cst.FragmentHint::Expr,
    ) {
      Some(value) => value
      None =>
        @cst.FrontendAdapter::parse(frontend, source) catch {
          err => raise SgError::ParseFailed(lang~, detail=Show::to_string(err))
        }
    }
  } else {
    @cst.FrontendAdapter::parse(frontend, source) catch {
      err => raise SgError::ParseFailed(lang~, detail=Show::to_string(err))
    }
  }
  let dump = @cst.dump_cst_sexp(tree)
  if include_trivia {
    dump
  } else {
    filter_trivia_dump(dump)
  }
}

///|
pub fn Engine::rewrite_bytes(
  self : Engine,
  lang~ : @cst.LangId,
  source~ : Bytes,
  rules~ : ArrayView[@matcher.CompiledRule],
  config? : @rewriter.FixpointConfig,
) -> @rewriter.RewriteOutcome raise SgError {
  let frontend = self.frontend_of(lang)
  let cfg = match config {
    Some(value) => value
    None => @rewriter.FixpointConfig::default()
  }
  @rewriter.rewrite_fixpoint(frontend, source, rules.to_owned(), cfg) catch {
    err => raise SgError::ParseFailed(lang~, detail=Show::to_string(err))
  }
}

// ---------------------------------------------------------------------------
// Transaction preview
// ---------------------------------------------------------------------------

///|
priv struct FileWork {
  lang : @cst.LangId
  path : String
  before : Bytes
  after : Bytes
  outcome : @rewriter.RewriteOutcome
  rule_id : String
}

///|
fn rules_for_language(
  rules : ArrayView[@matcher.CompiledRule],
  lang : @cst.LangId,
) -> Array[@matcher.CompiledRule] {
  let out : Array[@matcher.CompiledRule] = Array()
  for rule in rules {
    if rule.language() == lang {
      out.push(rule)
    }
  }
  out
}

///|
fn pick_rule_id(
  work : FileWork,
  old_start : Int32,
  old_end : Int32,
) -> String {
  for edit in work.outcome.applied_edits {
    let overlaps = if old_start == old_end {
      edit.span.start <= old_start && old_start <= edit.span.end
    } else {
      edit.span.start < old_end && old_start < edit.span.end
    }
    if overlaps {
      return edit.rule_id
    }
  }
  work.rule_id
}

///|
fn global_patches_for_file(work : FileWork) -> Array[@rewriter.GlobalPatch] {
  let regions = @tx.diff_byte_regions(work.before, work.after)
  let before_index = @cst.LineIndex::from_bytes(work.before)
  let after_index = @cst.LineIndex::from_bytes(work.after)
  let out : Array[@rewriter.GlobalPatch] = Array()
  for region in regions {
    let (old_start_line, _) = before_index.byte_to_utf16_pos(region.old_start)
    let (old_end_line, _) = before_index.byte_to_utf16_pos(region.old_end)
    let (new_start_line, _) = after_index.byte_to_utf16_pos(region.new_start)
    let (new_end_line, _) = after_index.byte_to_utf16_pos(region.new_end)
    let original = work.before[region.old_start.to_int():region.old_end.to_int()]
    let replacement = work.after[region.new_start.to_int():region.new_end.to_int()].to_owned()
    out.push({
      path: work.path,
      rule_id: pick_rule_id(work, region.old_start, region.old_end),
      old_span: @cst.ByteSpan::new(region.old_start, region.old_end),
      replacement,
      old_start_line,
      old_end_line,
      new_start_line,
      new_end_line,
      original_snippet: @utf8.decode_lossy(original),
      attempted_snippet: @utf8.decode_lossy(replacement[:]),
    })
  }
  out
}

///|
fn count_accepted(
  accepted : Array[@rewriter.GlobalPatch],
  path : String,
) -> Int32 {
  let mut count = 0
  for patch in accepted {
    if patch.path == path {
      count = count + 1
    }
  }
  count.to_int()
}

///|
fn rejected_info_from_global(rejected : @rewriter.RejectedGlobalPatch) -> @tx.RejectedEditInfo {
  {
    rule_id: rejected.patch.rule_id,
    tier: rejected.tier,
    span: rejected.patch.old_span,
    start_line: rejected.patch.old_start_line,
    end_line: rejected.patch.old_end_line,
    original_snippet: rejected.patch.original_snippet,
    attempted_snippet: rejected.patch.attempted_snippet,
    reason: rejected.reason,
  }
}

///|
fn stop_reason_name(reason : @rewriter.FixpointStopReason) -> String {
  match reason {
    @rewriter.FixpointStopReason::Converged => "converged"
    @rewriter.FixpointStopReason::MaxIterationsReached(_) => "max_iterations"
    @rewriter.FixpointStopReason::CycleDetected(..) => "cycle_detected"
    @rewriter.FixpointStopReason::GrowthLimitExceeded(..) =>
      "growth_limit_exceeded"
  }
}

///|
fn parse_error_count(
  frontend : &@cst.FrontendAdapter,
  bytes : Bytes,
  fallback : Int32,
) -> Int32 {
  let tree = @cst.FrontendAdapter::parse(frontend, bytes) catch {
    _ => return fallback
  }
  tree.error_count()
}

///|
pub fn Engine::preview_transaction(
  self : Engine,
  workspace_root~ : String,
  files~ : Array[(@cst.LangId, String, Bytes)],
  rules~ : ArrayView[@matcher.CompiledRule],
  fixpoint? : @rewriter.FixpointConfig,
  oracle? : &@tx.SemanticOracle,
  type_guard? : @tx.TypeGuardConfig,
) -> @tx.PreparedTx raise SgError {
  let fixpoint_config = match fixpoint {
    Some(value) => value
    None => @rewriter.FixpointConfig::default()
  }
  let guard_config = match type_guard {
    Some(value) => value
    None => @tx.TypeGuardConfig::default()
  }
  let works : Array[FileWork] = Array()
  let base_files : Map[String, Bytes] = Map([])
  for entry in files {
    let (lang, path, before) = entry
    let frontend = self.frontend_of(lang)
    let applicable = rules_for_language(rules, lang)
    let rule_id = if applicable.length() == 1 {
      applicable[0].id()
    } else {
      ""
    }
    let outcome = @rewriter.rewrite_fixpoint(
      frontend,
      before,
      applicable,
      fixpoint_config,
    ) catch {
      err => raise SgError::ParseFailed(lang~, detail=Show::to_string(err))
    }
    base_files.set(path, before)
    works.push({
      lang,
      path,
      before,
      after: outcome.output_bytes,
      outcome,
      rule_id,
    })
  }
  let all_global : Array[@rewriter.GlobalPatch] = Array()
  for work in works {
    for patch in global_patches_for_file(work) {
      all_global.push(patch)
    }
  }
  let mut tier2_verified = false
  let mut tier2_checks = 0
  let mut tier2_name : String? = None
  let mut rejected_globals : Array[@rewriter.RejectedGlobalPatch] = Array()
  let mut accepted_globals = all_global.copy()
  match oracle {
    Some(semantic) => {
      tier2_name = Some(@tx.SemanticOracle::name(semantic))
      if guard_config.enabled && !all_global.is_empty() {
        let result = @rewriter.run_tier2_type_guard(
          semantic,
          workspace_root,
          base_files,
          all_global,
          guard_config,
        ) catch {
          err =>
            raise SgError::OracleFailed(
              oracle=@tx.SemanticOracle::name(semantic),
              detail=Show::to_string(err),
            )
        }
        tier2_verified = result.verified
        tier2_checks = result.checks_used
        rejected_globals = result.rejected
        accepted_globals = result.accepted
      }
    }
    None => ()
  }
  let staged = if rejected_globals.is_empty() {
    let map : Map[String, Bytes] = Map([])
    for work in works {
      map.set(work.path, work.after)
    }
    map
  } else {
    @rewriter.materialize_files(base_files, accepted_globals)
  }
  let entries : Array[@tx.FileTxEntry] = Array()
  let diagnostics : Array[@tx.FilePreviewDiagnostic] = Array()
  for work in works {
    let final_after = match staged.get(work.path) {
      Some(value) => value
      None => work.after
    }
    let frontend = self.frontend_of(work.lang)
    let final_errors = parse_error_count(
      frontend,
      final_after,
      work.outcome.final_errors,
    )
    let rejected : Array[@tx.RejectedEditInfo] = Array()
    for info in work.outcome.rejected_edits {
      rejected.push(info)
    }
    for global in rejected_globals {
      if global.patch.path == work.path {
        rejected.push(rejected_info_from_global(global))
      }
    }
    let applied_count = if rejected_globals.is_empty() {
      work.outcome.applied_edits.length().to_int()
    } else {
      count_accepted(accepted_globals, work.path)
    }
    entries.push({
      path: work.path,
      lang: work.lang,
      before_hash: @hash.to_hex16(@hash.xxh64(work.before[:])),
      after_hash: @hash.to_hex16(@hash.xxh64(final_after[:])),
      baseline_syntax_errors: work.outcome.baseline_errors,
      final_syntax_errors: final_errors,
      iterations: work.outcome.iterations,
      used_incremental: work.outcome.used_incremental,
      applied_count,
      rejected_edits: rejected,
      unified_diff: @diff_render.render_unified_diff(
        work.path,
        @utf8.decode_lossy(work.before[:]),
        @utf8.decode_lossy(final_after[:]),
      ),
      reverse_hunks: @tx.build_reverse_hunks(work.before, final_after),
    })
    diagnostics.push({
      path: work.path,
      stop_reason: stop_reason_name(work.outcome.stop_reason),
      changed: work.outcome.changed,
      rejected_count: rejected.length(),
    })
  }
  let rule_ids : Array[String] = Array()
  for rule in rules {
    if !rule_ids.contains(rule.id()) {
      rule_ids.push(rule.id())
    }
  }
  let tx_seed = StringBuilder()
  for entry in entries {
    tx_seed.write_string(entry.before_hash)
  }
  let tx_hash = @hash.to_hex16(@hash.xxh64(@utf8.encode(tx_seed.to_string())[:]))
  let tx_id = "tx-19700101-000000-" + tx_hash[0:8].to_owned()
  let certificate : @tx.PatchCertificate = {
    schema_version: @tx.CERT_SCHEMA_VERSION,
    tx_id,
    created_at_unix: 0L,
    engine_version: @tx.ENGINE_VERSION,
    workspace_root,
    rule_ids,
    tier1_syntax_guard: fixpoint_config.enforce_syntax_guard,
    tier2_type_oracle: tier2_name,
    tier2_verified,
    tier2_checks_used: tier2_checks,
    entries,
  }
  @tx.PreparedTx::with_diagnostics(certificate, staged, diagnostics)
}

// ---------------------------------------------------------------------------
// Rule self-tests
// ---------------------------------------------------------------------------

///|
pub fn Engine::verify_rule(
  self : Engine,
  rule : @rule.RuleConfig,
  valid_cases~ : ArrayView[String],
  invalid_cases~ : ArrayView[(String, String?)],
) -> VerificationReport raise SgError {
  let compiled = self.compile_rule(rule)
  let frontend = self.frontend_of(rule.language)
  let failures : Array[VerificationFailure] = Array()
  let mut index : Int32 = 0
  for code in valid_cases {
    let tree = @cst.FrontendAdapter::parse(
      frontend,
      @utf8.encode(code),
    ) catch {
      err =>
        raise SgError::ParseFailed(
          lang=rule.language,
          detail=Show::to_string(err),
        )
    }
    let matches = @matcher.match_all_rules(tree, [compiled])
    if matches.is_empty() {
      failures.push({
        case_index: index,
        valid_case: true,
        reason: "expected at least one match",
      })
    }
    index = index + 1
  }
  for entry in invalid_cases {
    let code = entry.0
    let expected = entry.1
    let _ = expected
    let tree = @cst.FrontendAdapter::parse(
      frontend,
      @utf8.encode(code),
    ) catch {
      err =>
        raise SgError::ParseFailed(
          lang=rule.language,
          detail=Show::to_string(err),
        )
    }
    let matches = @matcher.match_all_rules(tree, [compiled])
    if !matches.is_empty() {
      failures.push({
        case_index: index,
        valid_case: false,
        reason: "expected no match",
      })
    }
    index = index + 1
  }
  {
    rule_id: rule.id,
    passed: failures.is_empty(),
    failures,
  }
}
