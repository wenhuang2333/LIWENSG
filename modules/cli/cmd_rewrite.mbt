// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

///|
fn commit_prepared(
  store : @liwensg_native.TxStore,
  prepared : @tx.PreparedTx,
  allow_partial : Bool,
  cert : String?,
) -> @liwensg_native.CommitResult raise @tx.TxError {
  match cert {
    Some(path) =>
      store.commit(
        prepared,
        allow_partial_on_reject=allow_partial,
        extra_cert_path=path,
      )
    None => store.commit(prepared, allow_partial_on_reject=allow_partial)
  }
}

///|
fn render_rewrite_diff(prepared : @tx.PreparedTx) -> String {
  let buf = StringBuilder()
  for entry in prepared.certificate.entries {
    if entry.unified_diff != "" {
      buf.write_string(entry.unified_diff)
      if !entry.unified_diff.has_suffix("\n") {
        buf.write_string("\n")
      }
    }
  }
  buf.to_string()
}

///|
fn render_rewrite_pretty(
  prepared : @tx.PreparedTx,
  commit : @liwensg_native.CommitResult?,
) -> String {
  let certificate = prepared.certificate
  let buf = StringBuilder()
  buf.write_string("tx ")
  buf.write_string(certificate.tx_id)
  buf.write_string(": ")
  buf.write_string(certificate.entries.length().to_string())
  buf.write_string(" file(s)")
  let mut applied = 0
  let mut rejected = 0
  for entry in certificate.entries {
    applied = applied + entry.applied_count.to_int()
    rejected = rejected + entry.rejected_edits.length()
  }
  buf.write_string(", ")
  buf.write_string(applied.to_string())
  buf.write_string(" applied edit(s), ")
  buf.write_string(rejected.to_string())
  buf.write_string(" rejected edit(s)\n")
  for diagnostic in prepared.diagnostics() {
    buf.write_string("  ")
    buf.write_string(diagnostic.path)
    buf.write_string(": ")
    buf.write_string(diagnostic.stop_reason)
    if diagnostic.changed {
      buf.write_string(" (changed)")
    }
    buf.write_string("\n")
  }
  match commit {
    Some(result) => {
      buf.write_string("committed ")
      buf.write_string(result.files_written.to_string())
      buf.write_string(" file(s); certificate ")
      buf.write_string(result.certificate_path)
      buf.write_string("\n")
    }
    None => ()
  }
  let diff = render_rewrite_diff(prepared)
  if diff != "" {
    buf.write_string(diff)
  }
  buf.to_string()
}

///|
fn render_rewrite_json(
  prepared : @tx.PreparedTx,
  commit : @liwensg_native.CommitResult?,
) -> String {
  let diagnostics : Array[@json.Json] = Array()
  for diagnostic in prepared.diagnostics() {
    diagnostics.push(
      jobj([
        ("path", jstr(diagnostic.path)),
        ("stop_reason", jstr(diagnostic.stop_reason)),
        ("changed", jbool(diagnostic.changed)),
        ("rejected_count", jnum32(diagnostic.rejected_count)),
      ]),
    )
  }
  let fields : Array[(String, @json.Json)] = [
    ("changed", jbool(prepared_changed(prepared))),
    ("committed", jbool(commit is Some(_))),
    ("certificate", prepared.certificate.to_json()),
    ("diagnostics", jarr(diagnostics)),
  ]
  match commit {
    Some(result) => {
      let hashes : Array[(String, @json.Json)] = Array()
      for path, hash in result.new_hashes {
        hashes.push((path, jstr(hash)))
      }
      fields.push(("cert_path", jstr(result.certificate_path)))
      fields.push(("new_hashes", jobj(hashes)))
      fields.push(("files_written", jnum32(result.files_written)))
    }
    None => fields.push(("cert_path", jnull()))
  }
  jobj(fields).stringify(indent=2)
}

///|
fn rejected_matches(prepared : @tx.PreparedTx) -> Array[ScanMatch] {
  let out : Array[ScanMatch] = Array()
  for entry in prepared.certificate.entries {
    for rejected in entry.rejected_edits {
      out.push({
        file: entry.path,
        rule_id: rejected.rule_id,
        severity: @rule.Severity::Warning,
        message: rejected.reason,
        span: rejected.span,
        start_line: rejected.start_line,
        start_col: 1,
        end_line: rejected.end_line,
        end_col: 1,
        byte_offset: rejected.span.start,
        byte_length: rejected.span.length(),
        matched_text: rejected.original_snippet,
        fix: None,
        captures: [],
      })
    }
  }
  out
}

///|
fn render_rewrite_sarif(
  prepared : @tx.PreparedTx,
  rules : Array[@matcher.CompiledRule],
) -> String {
  let metas : Array[SarifRuleMeta] = Array()
  let seen : Map[String, Bool] = Map([])
  for rule in rules {
    if !seen.contains(rule.id()) {
      seen.set(rule.id(), true)
      metas.push(sarif_meta_of_rule(rule.config()))
    }
  }
  build_sarif(rejected_matches(prepared), metas, all_rejected(prepared))
}

///|
fn render_rewrite_report(
  args : CliArgs,
  prepared : @tx.PreparedTx,
  rules : Array[@matcher.CompiledRule],
  commit : @liwensg_native.CommitResult?,
) -> String {
  match args.format {
    "diff" => render_rewrite_diff(prepared)
    "json" => render_rewrite_json(prepared, commit)
    "sarif" => render_rewrite_sarif(prepared, rules)
    "github" => render_github_annotations(rejected_matches(prepared))
    _ => render_rewrite_pretty(prepared, commit)
  }
}

///|
pub fn cmd_rewrite(args : CliArgs, root : String) -> CliOutcome {
  let engine = match build_engine() {
    Ok(engine) => engine
    Err(message) => return fail_out(2, "liwensg: " + message)
  }
  let sources = match collect_sources(root, args) {
    Ok(sources) => sources
    Err(message) => return fail_out(2, "liwensg: " + message)
  }
  if sources.is_empty() {
    return ok_out("liwensg: no source files matched\n")
  }
  let rules = match prepare_rules(engine, args, root, sources) {
    Ok(rules) => rules
    Err(outcome) => return outcome
  }
  let files : Array[(@cst.LangId, String, Bytes)] = Array()
  for source in sources {
    files.push((source.lang, source.path, source.bytes))
  }
  let config = fixpoint_config(args)
  let prepared = if args.type_guard {
    let oracle = @liwensg_native.MoonCheckOracle::new()
    let guard_cfg : @tx.TypeGuardConfig = {
      enabled: true,
      max_type_checks: 12,
      per_check_timeout_ms: 30_000,
      deny_new_warnings: false,
      proximity_lines: 2,
    }
    engine.preview_transaction(
      workspace_root=root,
      files~,
      rules~,
      fixpoint=config,
      oracle~,
      type_guard=guard_cfg,
    ) catch {
      e => return fail_out(2, "liwensg: " + Show::to_string(e))
    }
  } else {
    engine.preview_transaction(
      workspace_root=root,
      files~,
      rules~,
      fixpoint=config,
    ) catch {
      e => return fail_out(2, "liwensg: " + Show::to_string(e))
    }
  }
  let changed = prepared_changed(prepared)
  let rejected = rejection_count(prepared)
  let cycle = has_cycle_or_growth(prepared)
  if args.check {
    let report = render_rewrite_report(args, prepared, rules, None)
    if changed {
      return outcome(1, report, "")
    }
    return ok_out(if report == "" { "liwensg: no changes\n" } else { report })
  }
  if !args.fix {
    match args.cert {
      Some(path) =>
        match
          write_output_file(
            root,
            path,
            prepared.certificate.to_json_string(indent=2),
          ) {
          Ok(_) => ()
          Err(message) => return fail_out(2, "liwensg: " + message)
        }
      None => ()
    }
    let report = render_rewrite_report(args, prepared, rules, None)
    if cycle {
      return outcome(
        3, report, "liwensg: cycle or growth limit detected; refusing to rewrite\n",
      )
    }
    if rejected > 0 {
      return outcome(
        3,
        report,
        "liwensg: " +
        rejected.to_string() +
        " edit(s) rejected by the conservation guards (use --allow-partial with --fix)\n",
      )
    }
    return outcome(
      0,
      if report == "" {
        "liwensg: no changes\n"
      } else {
        report
      },
      "",
    )
  }
  // --fix path
  if cycle {
    return outcome(
      3,
      render_rewrite_report(args, prepared, rules, None),
      "liwensg: cycle or growth limit detected; refusing to commit\n",
    )
  }
  if rejected > 0 && !args.allow_partial {
    return outcome(
      3,
      render_rewrite_report(args, prepared, rules, None),
      "liwensg: " +
      rejected.to_string() +
      " edit(s) rejected by the conservation guards; pass --allow-partial to commit the safe subset\n",
    )
  }
  let store = @liwensg_native.TxStore::new(root) catch {
    e => return fail_out(2, "liwensg: " + Show::to_string(e))
  }
  let result = commit_prepared(store, prepared, args.allow_partial, args.cert) catch {
    @tx.TxError::StaleFileConflict(paths~) =>
      return outcome(
        3,
        "",
        "liwensg: stale file conflict: " + paths.join(", ") + "\n",
      )
    @tx.TxError::UnacknowledgedRejections(count~) =>
      return outcome(
        3,
        "",
        "liwensg: " + count.to_string() + " unacknowledged rejected edit(s)\n",
      )
    e => return fail_out(2, "liwensg: commit failed: " + Show::to_string(e))
  }
  outcome(0, render_rewrite_report(args, prepared, rules, Some(result)), "")
}
