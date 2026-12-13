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

// ---------------------------------------------------------------------------
// Flat JSON ABI for the browser Playground
// ---------------------------------------------------------------------------
//
// Every export takes one JSON string and returns one JSON string using a
// stable envelope:
//   success: {"ok":true,"data":{...},"elapsed_ms":1.42}
//   failure: {"ok":false,"error":{"code":"...","message":"..."},"elapsed_ms":1.42}

///|
pub(all) struct AbiError {
  code : String
  message : String
}

///|
fn abi_error(code : String, message : String) -> AbiError {
  { code, message, }
}

///|
fn abi_envelope(
  started : UInt64,
  result : Result[@json.Json, AbiError],
) -> String {
  let elapsed = (@env.now() - started).to_double()
  match result {
    Ok(data) =>
      wj_obj([
        ("ok", wj_bool(true)),
        ("data", data),
        ("elapsed_ms", @json.Json::number(elapsed)),
      ]).stringify()
    Err(error) =>
      wj_obj([
        ("ok", wj_bool(false)),
        (
          "error",
          wj_obj([
            ("code", wj_str(error.code)),
            ("message", wj_str(error.message)),
          ]),
        ),
        ("elapsed_ms", @json.Json::number(elapsed)),
      ]).stringify()
  }
}

///|
fn parse_request(request : String) -> Result[@json.Json, AbiError] {
  let json = @json.parse(request) catch {
    _ => return Err(abi_error("INVALID_JSON", "request is not valid JSON"))
  }
  match json {
    @json.Json::Object(_) => Ok(json)
    _ => Err(abi_error("INVALID_JSON", "request must be a JSON object"))
  }
}

///|
fn abi_engine() -> Result[@engine.Engine, AbiError] {
  let engine = @engine.Engine::new()
  engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
  let ts = @lang_ts.TypeScriptFrontend::new() catch {
    e => return Err(abi_error("ENGINE_UNAVAILABLE", Show::to_string(e)))
  }
  engine.register_frontend(ts)
  let tsx = @lang_ts.TsxFrontend::new() catch {
    e => return Err(abi_error("ENGINE_UNAVAILABLE", Show::to_string(e)))
  }
  engine.register_frontend(tsx)
  let py = @lang_python.PythonFrontend::new() catch {
    e => return Err(abi_error("ENGINE_UNAVAILABLE", Show::to_string(e)))
  }
  engine.register_frontend(py)
  let rs = @lang_rust.RustFrontend::new() catch {
    e => return Err(abi_error("ENGINE_UNAVAILABLE", Show::to_string(e)))
  }
  engine.register_frontend(rs)
  let js = @lang_fallback.JavaScriptFrontend::new() catch {
    e => return Err(abi_error("ENGINE_UNAVAILABLE", Show::to_string(e)))
  }
  engine.register_frontend(js)
  let json = @lang_fallback.JsonFrontend::new() catch {
    e => return Err(abi_error("ENGINE_UNAVAILABLE", Show::to_string(e)))
  }
  engine.register_frontend(json)
  Ok(engine)
}

///|
fn abi_lang(req : @json.Json) -> Result[@cst.LangId, AbiError] {
  let name = match wj_get_string(req, "lang") {
    Some(value) => value
    None => return Err(abi_error("MISSING_FIELD", "`lang` is required"))
  }
  match @cst.LangId::from_name(name) {
    @cst.LangId::Custom(_) =>
      Err(abi_error("UNKNOWN_LANGUAGE", "unknown language \"" + name + "\""))
    lang => Ok(lang)
  }
}

///|
fn abi_strictness(req : @json.Json) -> Result[@rule.MatchStrictness, AbiError] {
  let name = match wj_get_string(req, "strictness") {
    Some(value) => value
    None => "smart"
  }
  match @rule.MatchStrictness::from_name(name) {
    Some(value) => Ok(value)
    None =>
      Err(abi_error("INVALID_ARGUMENTS", "unknown strictness \"" + name + "\""))
  }
}

///|
fn stop_reason_name(reason : @rewriter.FixpointStopReason) -> String {
  match reason {
    @rewriter.FixpointStopReason::Converged => "converged"
    @rewriter.FixpointStopReason::MaxIterationsReached(_) => "max_iterations"
    @rewriter.FixpointStopReason::CycleDetected(_) => "cycle_detected"
    @rewriter.FixpointStopReason::GrowthLimitExceeded(_) =>
      "growth_limit_exceeded"
  }
}

///|
fn abi_pattern_rules(
  engine : @engine.Engine,
  lang : @cst.LangId,
  pattern : String,
  rewrite : String?,
  strictness : @rule.MatchStrictness,
) -> Result[Array[@matcher.CompiledRule], AbiError] {
  let compiled = match rewrite {
    Some(template) =>
      engine.compile_pattern(lang~, pattern~, strictness~, rewrite=template) catch {
        e => return Err(abi_error("PATTERN_COMPILE_FAILED", Show::to_string(e)))
      }
    None =>
      engine.compile_pattern(lang~, pattern~, strictness~) catch {
        e => return Err(abi_error("PATTERN_COMPILE_FAILED", Show::to_string(e)))
      }
  }
  Ok([compiled])
}

///|
fn abi_rule_json_rules(
  engine : @engine.Engine,
  req : @json.Json,
) -> Result[Array[@matcher.CompiledRule], AbiError] {
  let value = match wj_field(req, "rule_json") {
    Some(value) => value
    None => return Err(abi_error("MISSING_FIELD", "`rule_json` is required"))
  }
  let config = @rule.RuleConfig::from_json(value) catch {
    e => return Err(abi_error("INVALID_RULE_SCHEMA", Show::to_string(e)))
  }
  let compiled = engine.compile_rule(config) catch {
    e => return Err(abi_error("RULE_COMPILE_FAILED", Show::to_string(e)))
  }
  Ok([compiled])
}

///|
fn abi_preset_rules(
  engine : @engine.Engine,
  lang : @cst.LangId,
  spec : String,
  rewrite : String?,
  strictness : @rule.MatchStrictness,
) -> Result[Array[@matcher.CompiledRule], AbiError] {
  if spec.has_prefix("builtin:") ||
    spec.has_prefix("moonbit-1.0") ||
    spec.has_prefix("starter-polyglot") {
    let configs = match @liwensg_rulesets.lookup_builtin_ruleset(spec) {
      Some(configs) => configs
      None =>
        return Err(
          abi_error("UNKNOWN_PRESET", "unknown rules preset \"" + spec + "\""),
        )
    }
    let out : Array[@matcher.CompiledRule] = Array()
    for config in configs {
      if config.language == lang {
        let compiled = engine.compile_rule(config) catch {
          e => return Err(abi_error("RULE_COMPILE_FAILED", Show::to_string(e)))
        }
        out.push(compiled)
      }
    }
    if out.is_empty() {
      return Err(
        abi_error(
          "EMPTY_PRESET",
          "preset \"" + spec + "\" has no rule for " + lang.name(),
        ),
      )
    }
    Ok(out)
  } else {
    abi_pattern_rules(engine, lang, spec, rewrite, strictness)
  }
}

// ---------------------------------------------------------------------------
// abi_dump_cst
// ---------------------------------------------------------------------------

///|
fn abi_dump_cst_inner(req : @json.Json) -> Result[@json.Json, AbiError] {
  let engine = match abi_engine() {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let lang = match abi_lang(req) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let source = match wj_get_string(req, "source") {
    Some(value) => value
    None => return Err(abi_error("MISSING_FIELD", "`source` is required"))
  }
  let bytes = @utf8.encode(source)
  let is_expr = wj_get_bool(req, "is_expr", false)
  let include_trivia = wj_get_bool(req, "include_trivia", false)
  let sexp = engine.dump_cst(lang~, source=bytes, is_expr~, include_trivia~) catch {
    e => return Err(abi_error("PARSE_FAILED", Show::to_string(e)))
  }
  let tree = if is_expr {
    engine.parse_fragment(lang~, source=bytes) catch {
      e => return Err(abi_error("PARSE_FAILED", Show::to_string(e)))
    }
  } else {
    engine.parse(lang~, source=bytes) catch {
      e => return Err(abi_error("PARSE_FAILED", Show::to_string(e)))
    }
  }
  let nodes : Array[@json.Json] = Array()
  let total = tree.node_count().to_int()
  for i = 0; i < total; i = i + 1 {
    let node = tree.node(i.to_int())
    if include_trivia || !node.is_trivia() {
      nodes.push(
        wj_obj([
          ("id", wj_int(i)),
          ("kind", wj_str(tree.kind_name_of(node.kind_id()))),
          ("field", wj_str(tree.field_name_of(node.field_id()))),
          ("span", wj_arr([wj_int32(node.start()), wj_int32(node.end())])),
          ("named", wj_bool(node.is_named())),
        ]),
      )
    }
  }
  Ok(
    wj_obj([
      ("error_count", wj_int32(tree.error_count())),
      ("cst_sexp", wj_str(sexp)),
      ("nodes", wj_arr(nodes)),
    ]),
  )
}

///|
#export_name("abi_dump_cst")
pub fn abi_dump_cst(request : String) -> String {
  let started = @env.now()
  let result = match parse_request(request) {
    Ok(req) => abi_dump_cst_inner(req)
    Err(error) => Err(error)
  }
  abi_envelope(started, result)
}

// ---------------------------------------------------------------------------
// abi_search
// ---------------------------------------------------------------------------

///|
fn abi_captures(
  tree : @cst.CstTree,
  captures : Map[String, @matcher.Capture],
) -> @json.Json {
  let pairs : Array[(String, String)] = Array()
  for name, capture in captures {
    pairs.push((name, @rewriter.capture_text(capture, tree)))
  }
  pairs.sort_by(fn(a, b) { a.0.compare(b.0) })
  let fields : Array[(String, @json.Json)] = Array()
  for pair in pairs {
    fields.push((pair.0, wj_str(pair.1)))
  }
  wj_obj(fields)
}

///|
fn abi_search_inner(req : @json.Json) -> Result[@json.Json, AbiError] {
  let engine = match abi_engine() {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let lang = match abi_lang(req) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let source = match wj_get_string(req, "source") {
    Some(value) => value
    None => return Err(abi_error("MISSING_FIELD", "`source` is required"))
  }
  let strictness = match abi_strictness(req) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rules = if wj_field(req, "rule_json") is Some(_) {
    match abi_rule_json_rules(engine, req) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  } else {
    let pattern = match wj_get_string(req, "pattern") {
      Some(value) => value
      None =>
        return Err(
          abi_error("MISSING_FIELD", "`pattern` or `rule_json` is required"),
        )
    }
    match abi_pattern_rules(engine, lang, pattern, None, strictness) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  }
  let tree = engine.parse(lang~, source=@utf8.encode(source)) catch {
    e => return Err(abi_error("PARSE_FAILED", Show::to_string(e)))
  }
  let index = @cst.LineIndex::from_bytes(@utf8.encode(source))
  let matches : Array[@json.Json] = Array()
  for hit in engine.search_tree(tree, rules) {
    let (start_line, start_col) = index.byte_to_utf16_pos(hit.span.start)
    let (end_line, end_col) = index.byte_to_utf16_pos(hit.span.end)
    matches.push(
      wj_obj([
        ("rule_id", wj_str(hit.rule_id)),
        ("severity", wj_str(hit.severity.name())),
        ("message", wj_str(hit.message)),
        ("start_line", wj_int32(start_line)),
        ("start_col", wj_int32(start_col)),
        ("end_line", wj_int32(end_line)),
        ("end_col", wj_int32(end_col)),
        ("matched_text", wj_str(hit.text)),
        ("captures", abi_captures(tree, hit.captures)),
      ]),
    )
  }
  Ok(
    wj_obj([
      ("matches", wj_arr(matches)),
      (
        "stats",
        wj_obj([
          ("nodes_visited", wj_int32(tree.node_count())),
          ("pruned_subtrees", wj_int(0)),
        ]),
      ),
    ]),
  )
}

///|
#export_name("abi_search")
pub fn abi_search(request : String) -> String {
  let started = @env.now()
  let result = match parse_request(request) {
    Ok(req) => abi_search_inner(req)
    Err(error) => Err(error)
  }
  abi_envelope(started, result)
}

// ---------------------------------------------------------------------------
// abi_rewrite
// ---------------------------------------------------------------------------

///|
fn abi_rejected(rejected : @tx.RejectedEditInfo) -> @json.Json {
  wj_obj([
    ("rule_id", wj_str(rejected.rule_id)),
    ("tier", wj_str(rejected.tier.name())),
    ("start_line", wj_int32(rejected.start_line)),
    ("end_line", wj_int32(rejected.end_line)),
    ("original_snippet", wj_str(rejected.original_snippet)),
    ("attempted_snippet", wj_str(rejected.attempted_snippet)),
    ("reason", wj_str(rejected.reason)),
  ])
}

///|
fn abi_rewrite_inner(req : @json.Json) -> Result[@json.Json, AbiError] {
  let preset = match wj_get_string(req, "preset_id") {
    Some(id) =>
      match @liwensg_rulesets.lookup_playground_preset(id) {
        Some(value) => Some(value)
        None =>
          return Err(
            abi_error("UNKNOWN_PRESET", "unknown preset_id \"" + id + "\""),
          )
      }
    None => None
  }
  let lang = match wj_get_string(req, "lang") {
    Some(name) =>
      match @cst.LangId::from_name(name) {
        @cst.LangId::Custom(_) =>
          return Err(
            abi_error("UNKNOWN_LANGUAGE", "unknown language \"" + name + "\""),
          )
        value => value
      }
    None =>
      match preset {
        Some(value) => value.lang
        None => return Err(abi_error("MISSING_FIELD", "`lang` is required"))
      }
  }
  let source = match wj_get_string(req, "source") {
    Some(value) => value
    None =>
      match preset {
        Some(value) => value.source
        None => return Err(abi_error("MISSING_FIELD", "`source` is required"))
      }
  }
  let engine = match abi_engine() {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let strictness = match abi_strictness(req) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rewrite = match wj_get_string(req, "rewrite") {
    Some(value) => Some(value)
    None =>
      match preset {
        Some(value) => value.rewrite
        None => None
      }
  }
  let rules = if wj_field(req, "rule_json") is Some(_) {
    match abi_rule_json_rules(engine, req) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  } else {
    let explicit_pattern = wj_get_string(req, "pattern")
    match explicit_pattern {
      Some(pattern) =>
        match abi_pattern_rules(engine, lang, pattern, rewrite, strictness) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
      None =>
        match preset {
          Some(value) =>
            match
              abi_preset_rules(
                engine,
                lang,
                value.rule_or_pattern,
                rewrite,
                strictness,
              ) {
              Ok(rules) => rules
              Err(error) => return Err(error)
            }
          None =>
            return Err(
              abi_error(
                "MISSING_FIELD", "`pattern`, `rule_json` or `preset_id` is required",
              ),
            )
        }
    }
  }
  let fixpoint = match wj_field(req, "fixpoint") {
    Some(value) =>
      match wj_bool_of(value) {
        Some(flag) => flag
        None =>
          match preset {
            Some(value) => value.fixpoint
            None => true
          }
      }
    None =>
      match preset {
        Some(value) => value.fixpoint
        None => true
      }
  }
  let max_iterations = wj_get_int(req, "max_iterations", 16)
  if max_iterations < 1 || max_iterations > 32 {
    return Err(
      abi_error(
        "INVALID_ARGUMENTS", "`max_iterations` must be between 1 and 32",
      ),
    )
  }
  let enable_incremental = wj_get_bool(req, "enable_incremental", true)
  let base = @rewriter.FixpointConfig::default()
  let config : @rewriter.FixpointConfig = {
    ..base,
    max_iterations: if fixpoint {
      max_iterations
    } else {
      1
    },
    enforce_syntax_guard: true,
    enable_incremental,
  }
  let bytes = @utf8.encode(source)
  let outcome = engine.rewrite_bytes(lang~, source=bytes, rules~, config~) catch {
    e => return Err(abi_error("REWRITE_FAILED", Show::to_string(e)))
  }
  let output = @utf8.decode_lossy(outcome.output_bytes[:])
  let applied : Array[@json.Json] = Array()
  for edit in outcome.applied_edits {
    applied.push(
      wj_obj([
        ("rule_id", wj_str(edit.rule_id)),
        ("span", wj_arr([wj_int32(edit.span.start), wj_int32(edit.span.end)])),
        ("node_id", wj_int32(edit.node_id)),
        ("iteration", wj_int32(edit.iteration)),
      ]),
    )
  }
  let rejected : Array[@json.Json] = Array()
  for item in outcome.rejected_edits {
    rejected.push(abi_rejected(item))
  }
  let traces : Array[@json.Json] = Array()
  for trace in outcome.iteration_traces {
    traces.push(
      wj_obj([
        ("iter", wj_int32(trace.iter)),
        ("applied_count", wj_int32(trace.applied_count)),
        ("rejected_count", wj_int32(trace.rejected_count)),
        ("used_incremental", wj_bool(trace.used_incremental)),
        ("dirty_span_count", wj_int32(trace.dirty_span_count)),
        ("parse_count", wj_int32(trace.parse_count)),
      ]),
    )
  }
  let reason = stop_reason_name(outcome.stop_reason)
  let certificate = wj_obj([
    ("schema_version", wj_str("liwensg.abi-cert/v1")),
    ("engine_version", wj_str(@tx.ENGINE_VERSION)),
    ("lang", wj_str(lang.name())),
    ("tier1_syntax_guard", wj_bool(true)),
    ("tier2_type_oracle", wj_null()),
    ("tier2_verified", wj_bool(false)),
    ("tier2_checks_used", wj_int(0)),
    ("stop_reason", wj_str(reason)),
    ("iterations", wj_int32(outcome.iterations)),
    ("before_hash", wj_str(outcome.before_hash)),
    ("after_hash", wj_str(outcome.output_hash)),
    ("applied_edits", wj_arr(applied)),
    ("rejected_edits", wj_arr(rejected)),
    ("traces", wj_arr(traces)),
  ])
  Ok(
    wj_obj([
      ("output", wj_str(output)),
      (
        "unified_diff",
        wj_str(@diff_render.render_unified_diff("source", source, output)),
      ),
      ("stop_reason", wj_str(reason)),
      ("iterations", wj_int32(outcome.iterations)),
      ("used_incremental", wj_bool(outcome.used_incremental)),
      ("applied_edits", wj_arr(applied)),
      ("rejected_edits", wj_arr(rejected)),
      ("traces", wj_arr(traces)),
      ("certificate_json", wj_str(certificate.stringify(indent=2))),
    ]),
  )
}

///|
#export_name("abi_rewrite")
pub fn abi_rewrite(request : String) -> String {
  let started = @env.now()
  let result = match parse_request(request) {
    Ok(req) => abi_rewrite_inner(req)
    Err(error) => Err(error)
  }
  abi_envelope(started, result)
}

// ---------------------------------------------------------------------------
// abi_list_languages / abi_list_presets
// ---------------------------------------------------------------------------

///|
fn language_json(
  engine : @engine.Engine,
  id : String,
  name : String,
  lang : @cst.LangId,
  extensions : Array[String],
) -> @json.Json {
  let ext_json : Array[@json.Json] = Array()
  for ext in extensions {
    ext_json.push(wj_str(ext))
  }
  wj_obj([
    ("id", wj_str(id)),
    ("name", wj_str(name)),
    ("incremental_supported", wj_bool(engine.supports_incremental(lang))),
    ("extensions", wj_arr(ext_json)),
  ])
}

///|
fn abi_list_languages_inner() -> Result[@json.Json, AbiError] {
  let engine = match abi_engine() {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(
    wj_obj([
      (
        "languages",
        wj_arr([
          language_json(engine, "moonbit", "MoonBit", @cst.LangId::MoonBit, [
            ".mbt", ".mbtx",
          ]),
          language_json(
            engine,
            "typescript",
            "TypeScript",
            @cst.LangId::TypeScript,
            [".ts", ".mts", ".cts"],
          ),
          language_json(engine, "tsx", "TSX", @cst.LangId::Tsx, [".tsx"]),
          language_json(engine, "python", "Python", @cst.LangId::Python, [".py"]),
          language_json(engine, "rust", "Rust", @cst.LangId::Rust, [".rs"]),
          language_json(
            engine,
            "javascript",
            "JavaScript",
            @cst.LangId::JavaScript,
            [".js", ".mjs", ".cjs", ".jsx"],
          ),
          language_json(engine, "json", "JSON", @cst.LangId::Json, [".json"]),
        ]),
      ),
    ]),
  )
}

///|
#export_name("abi_list_languages")
pub fn abi_list_languages() -> String {
  let started = @env.now()
  abi_envelope(started, abi_list_languages_inner())
}

///|
fn abi_list_presets_inner() -> Result[@json.Json, AbiError] {
  let presets : Array[@json.Json] = Array()
  for preset in @liwensg_rulesets.builtin_playground_presets() {
    presets.push(
      wj_obj([
        ("id", wj_str(preset.id)),
        ("title", wj_str(preset.title)),
        ("badge", wj_str(preset.badge)),
        ("lang", wj_str(preset.lang.name())),
        ("source", wj_str(preset.source)),
        ("rule_or_pattern", wj_str(preset.rule_or_pattern)),
        (
          "rewrite",
          match preset.rewrite {
            Some(value) => wj_str(value)
            None => wj_null()
          },
        ),
        ("fixpoint", wj_bool(preset.fixpoint)),
      ]),
    )
  }
  Ok(wj_obj([("presets", wj_arr(presets))]))
}

///|
#export_name("abi_list_presets")
pub fn abi_list_presets() -> String {
  let started = @env.now()
  abi_envelope(started, abi_list_presets_inner())
}
