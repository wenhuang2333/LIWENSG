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
// The five transactional MCP tools
// ---------------------------------------------------------------------------
//
// Every handler is pure with respect to the transport: it receives parsed JSON
// arguments and returns either a JSON payload or a structured `ToolFailure`.
// `protocol.mbt` is solely responsible for JSON-RPC framing.

///|
pub const MCP_MAX_FILES : Int = 2_000

///|
pub const MCP_MAX_CODE_BYTES : Int = 65_536

///|
pub const MCP_MAX_DIFF_BYTES : Int = 262_144

///|
pub const MCP_MAX_MATCHES : Int32 = 500

///|
/// A structured tool-level error. `code` is the stable string machine callers
/// branch on; `message` is for the agent transcript.
pub(all) struct ToolFailure {
  code : String
  message : String
}

///|
pub fn tool_failure(code : String, message : String) -> ToolFailure {
  { code, message }
}

///|
priv struct McpSource {
  path : String
  lang : @cst.LangId
  bytes : Bytes
}

///|
pub(all) struct McpServer {
  root : String
  sandbox : @liwensg_native.PathSandbox
  engine : @engine.Engine
  cache : SessionCache
}

///|
fn build_engine() -> Result[@engine.Engine, String] {
  let engine = @engine.Engine::new()
  engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
  let ts = @lang_ts.TypeScriptFrontend::new() catch {
    e => return Err("typescript frontend unavailable: " + Show::to_string(e))
  }
  engine.register_frontend(ts)
  let tsx = @lang_ts.TsxFrontend::new() catch {
    e => return Err("tsx frontend unavailable: " + Show::to_string(e))
  }
  engine.register_frontend(tsx)
  let py = @lang_python.PythonFrontend::new() catch {
    e => return Err("python frontend unavailable: " + Show::to_string(e))
  }
  engine.register_frontend(py)
  let rs = @lang_rust.RustFrontend::new() catch {
    e => return Err("rust frontend unavailable: " + Show::to_string(e))
  }
  engine.register_frontend(rs)
  let js = @lang_fallback.JavaScriptFrontend::new() catch {
    e => return Err("javascript frontend unavailable: " + Show::to_string(e))
  }
  engine.register_frontend(js)
  let json = @lang_fallback.JsonFrontend::new() catch {
    e => return Err("json frontend unavailable: " + Show::to_string(e))
  }
  engine.register_frontend(json)
  Ok(engine)
}

///|
pub fn McpServer::new(workspace : String) -> Result[McpServer, String] {
  let engine = match build_engine() {
    Ok(engine) => engine
    Err(message) => return Err(message)
  }
  let sandbox = @liwensg_native.PathSandbox::new(workspace) catch {
    e => return Err("invalid workspace " + workspace + ": " + Show::to_string(e))
  }
  Ok({
    root: sandbox.root(),
    sandbox,
    engine,
    cache: SessionCache::new(),
  })
}

///|
fn lang_from_name(name : String) -> @cst.LangId? {
  match @cst.LangId::from_name(name) {
    @cst.LangId::Custom(_) => None
    lang => Some(lang)
  }
}

///|
fn lang_accepts(path : String, lang : @cst.LangId) -> Bool {
  match detect_language_by_extension(path) {
    None => true
    Some(detected) => detected == lang
  }
}

///|
fn detect_language_by_extension(path : String) -> @cst.LangId? {
  let lower = path.to_lower()
  if lower.has_suffix(".mbt") || lower.has_suffix(".mbtx") {
    Some(@cst.LangId::MoonBit)
  } else if lower.has_suffix(".ts") ||
    lower.has_suffix(".mts") ||
    lower.has_suffix(".cts") {
    Some(@cst.LangId::TypeScript)
  } else if lower.has_suffix(".tsx") {
    Some(@cst.LangId::Tsx)
  } else if lower.has_suffix(".py") {
    Some(@cst.LangId::Python)
  } else if lower.has_suffix(".rs") {
    Some(@cst.LangId::Rust)
  } else if lower.has_suffix(".js") ||
    lower.has_suffix(".mjs") ||
    lower.has_suffix(".cjs") ||
    lower.has_suffix(".jsx") {
    Some(@cst.LangId::JavaScript)
  } else if lower.has_suffix(".json") {
    Some(@cst.LangId::Json)
  } else {
    None
  }
}

// ---------------------------------------------------------------------------
// Sandboxed file collection
// ---------------------------------------------------------------------------

///|
fn path_selected(path : String, prefix : String) -> Bool {
  prefix == "" || path == prefix || path.has_prefix(prefix + "/")
}

///|
fn collect_sources(
  server : McpServer,
  paths : Array[String],
  lang_filter : @cst.LangId?,
) -> Result[Array[McpSource], ToolFailure] {
  let file_specs : Array[String] = Array()
  let dir_specs : Array[String] = Array()
  for raw in paths {
    let abs = server.sandbox.resolve(raw) catch {
      e =>
        return Err(
          tool_failure(
            "SANDBOX_VIOLATION",
            "path \"" + raw + "\" is outside the workspace sandbox: " +
            Show::to_string(e),
          ),
        )
    }
    let rel = server.sandbox.relative(abs)
    if @liwensg_native.is_directory(abs) {
      dir_specs.push(rel)
    } else {
      file_specs.push(rel)
    }
  }
  let out : Array[McpSource] = Array()
  let seen : Map[String, Bool] = Map([])
  let mut selected_count = 0
  for rel in file_specs {
    match detect_language_by_extension(rel) {
      Some(lang) =>
        match lang_filter {
          Some(wanted) =>
            if lang != wanted || !lang_accepts(rel, wanted) {
              continue
            }
          None => ()
        }
      None =>
        match lang_filter {
          Some(_) => continue
          None => continue
        }
    }
    let bytes = server.sandbox.read_source(rel) catch {
      e =>
        return Err(
          tool_failure("IO_FAILED", "cannot read " + rel + ": " + Show::to_string(e)),
        )
    }
    match bytes {
      Some(bytes) =>
        if !seen.contains(rel) {
          seen.set(rel, true)
          out.push({
            path: rel,
            lang: match lang_filter {
              Some(lang) => lang
              None => (detect_language_by_extension(rel).unwrap())
            },
            bytes,
          })
          selected_count = selected_count + 1
        }
      None => ()
    }
  }
  let options : @liwensg_native.WalkOptions = {
    respect_gitignore: true,
    include_globs: Array(),
    exclude_globs: Array(),
    use_default_ignores: true,
    max_file_bytes: @liwensg_native.DEFAULT_MAX_FILE_BYTES,
  }
  let walker = @liwensg_native.WorkspaceWalker::new(server.sandbox, options~)
  let walked = walker.walk() catch {
    e =>
      return Err(
        tool_failure("IO_FAILED", "workspace walk failed: " + Show::to_string(e)),
      )
  }
  for file in walked {
    let mut selected = file_specs.contains(file.path)
    for prefix in dir_specs {
      if path_selected(file.path, prefix) {
        selected = true
        break
      }
    }
    if !selected || seen.contains(file.path) {
      continue
    }
    let lang = match lang_filter {
      Some(wanted) =>
        if lang_accepts(file.path, wanted) {
          Some(wanted)
        } else {
          None
        }
      None => detect_language_by_extension(file.path)
    }
    match lang {
      Some(lang) => {
        if selected_count >= MCP_MAX_FILES {
          return Err(
            tool_failure(
              "WORKSPACE_LIMIT",
              "too many files (limit " +
              MCP_MAX_FILES.to_string() +
              "); narrow `paths`",
            ),
          )
        }
        let bytes = server.sandbox.read_source(file.path) catch {
          e =>
            return Err(
              tool_failure(
                "IO_FAILED",
                "cannot read " + file.path + ": " + Show::to_string(e),
              ),
            )
        }
        match bytes {
          Some(bytes) => {
            seen.set(file.path, true)
            out.push({ path: file.path, lang, bytes })
            selected_count = selected_count + 1
          }
          None => ()
        }
      }
      None => ()
    }
  }
  out.sort_by(fn(a, b) { a.path.compare(b.path) })
  Ok(out)
}

// ---------------------------------------------------------------------------
// Rule construction
// ---------------------------------------------------------------------------

///|
fn strictness_of(args : @json.Json) -> Result[@rule.MatchStrictness, ToolFailure] {
  let name = match mj_get_string(args, "strictness") {
    Some(value) => value
    None => "smart"
  }
  match @rule.MatchStrictness::from_name(name) {
    Some(value) => Ok(value)
    None =>
      Err(
        tool_failure(
          "INVALID_ARGUMENTS",
          "unknown strictness \"" + name + "\"",
        ),
      )
  }
}

///|
fn compile_rules_for_sources(
  server : McpServer,
  args : @json.Json,
  sources : Array[McpSource],
) -> Result[Array[@matcher.CompiledRule], ToolFailure] {
  let rules : Array[@matcher.CompiledRule] = Array()
  let mut provided = false
  match mj_field(args, "rule") {
    Some(rule_json) => {
      provided = true
      let config = @rule.RuleConfig::from_json(rule_json) catch {
        e =>
          return Err(
            tool_failure("INVALID_RULE_SCHEMA", Show::to_string(e)),
          )
      }
      let compiled = server.engine.compile_rule(config) catch {
        e =>
          return Err(
            tool_failure("RULE_COMPILE_FAILED", Show::to_string(e)),
          )
      }
      rules.push(compiled)
    }
    None => ()
  }
  match mj_get_string(args, "rules_preset") {
    Some(preset) => {
      provided = true
      let configs = match @liwensg_rulesets.lookup_builtin_ruleset(preset) {
        Some(configs) => configs
        None =>
          return Err(
            tool_failure(
              "INVALID_ARGUMENTS",
              "unknown rules_preset \"" + preset + "\"",
            ),
          )
      }
      for config in configs {
        let compiled = server.engine.compile_rule(config) catch {
          e =>
            return Err(
              tool_failure("RULE_COMPILE_FAILED", Show::to_string(e)),
            )
        }
        rules.push(compiled)
      }
    }
    None => ()
  }
  match mj_get_string(args, "pattern") {
    Some(pattern) => {
      provided = true
      let strictness = match strictness_of(args) {
        Ok(value) => value
        Err(failure) => return Err(failure)
      }
      let rewrite = mj_get_string(args, "rewrite")
      let langs : Array[@cst.LangId] = Array()
      let seen : Map[String, Bool] = Map([])
      for source in sources {
        let key = source.lang.name()
        if !seen.contains(key) {
          seen.set(key, true)
          langs.push(source.lang)
        }
      }
      if langs.is_empty() {
        match mj_get_string(args, "lang") {
          Some(name) =>
            match lang_from_name(name) {
              Some(lang) => langs.push(lang)
              None =>
                return Err(
                  tool_failure(
                    "INVALID_ARGUMENTS",
                    "unknown language \"" + name + "\"",
                  ),
                )
            }
          None => ()
        }
      }
      for lang in langs {
        let compiled = match rewrite {
          Some(template) =>
            server.engine.compile_pattern(
              lang~,
              pattern~,
              strictness~,
              rewrite=template,
            ) catch {
              e =>
                return Err(
                  tool_failure("PATTERN_COMPILE_FAILED", Show::to_string(e)),
                )
            }
          None =>
            server.engine.compile_pattern(lang~, pattern~, strictness~) catch {
              e =>
                return Err(
                  tool_failure("PATTERN_COMPILE_FAILED", Show::to_string(e)),
                )
            }
        }
        rules.push(compiled)
      }
    }
    None => ()
  }
  if !provided {
    return Err(
      tool_failure(
        "INVALID_ARGUMENTS",
        "one of `pattern`, `rule` or `rules_preset` is required",
      ),
    )
  }
  Ok(rules)
}

// ---------------------------------------------------------------------------
// Tool 1: sg_dump_cst
// ---------------------------------------------------------------------------

///|
pub fn McpServer::tool_dump_cst(
  self : McpServer,
  args : @json.Json,
) -> Result[@json.Json, ToolFailure] {
  let lang_name = match mj_get_string(args, "lang") {
    Some(value) => value
    None =>
      return Err(tool_failure("INVALID_ARGUMENTS", "`lang` is required"))
  }
  let lang = match lang_from_name(lang_name) {
    Some(value) => value
    None =>
      return Err(
        tool_failure(
          "INVALID_ARGUMENTS",
          "unknown language \"" + lang_name + "\"",
        ),
      )
  }
  let code = match mj_get_string(args, "code") {
    Some(value) => value
    None =>
      return Err(tool_failure("INVALID_ARGUMENTS", "`code` is required"))
  }
  let code_bytes = @utf8.encode(code)
  if code_bytes.length() > MCP_MAX_CODE_BYTES {
    return Err(
      tool_failure(
        "INVALID_ARGUMENTS",
        "`code` exceeds the " + MCP_MAX_CODE_BYTES.to_string() + " byte limit",
      ),
    )
  }
  let is_expr = mj_get_bool(args, "is_expr", false)
  let include_trivia = mj_get_bool(args, "include_trivia", false)
  let sexp = self.engine.dump_cst(
    lang~,
    source=code_bytes,
    is_expr~,
    include_trivia~,
  ) catch {
    e => return Err(tool_failure("PARSE_FAILED", Show::to_string(e)))
  }
  let tree = if is_expr {
    self.engine.parse_fragment(lang~, source=code_bytes) catch {
      e => return Err(tool_failure("PARSE_FAILED", Show::to_string(e)))
    }
  } else {
    self.engine.parse(lang~, source=code_bytes) catch {
      e => return Err(tool_failure("PARSE_FAILED", Show::to_string(e)))
    }
  }
  let nodes : Array[@json.Json] = Array()
  let count = tree.node_count()
  for i = 0; i < count.to_int(); i = i + 1 {
    let node = tree.node(i.to_int())
    if include_trivia || !node.is_trivia() {
      nodes.push(
        mj_obj([
          ("id", mj_int(i)),
          ("kind", mj_str(tree.kind_name_of(node.kind_id()))),
          ("field", mj_str(tree.field_name_of(node.field_id()))),
          (
            "span",
            mj_arr([mj_int32(node.start()), mj_int32(node.end())]),
          ),
          ("named", mj_bool(node.is_named())),
        ]),
      )
    }
  }
  Ok(
    mj_obj([
      ("error_count", mj_int32(tree.error_count())),
      ("cst_sexp", mj_str(sexp)),
      ("nodes", mj_arr(nodes)),
    ]),
  )
}

// ---------------------------------------------------------------------------
// Tool 2: sg_search
// ---------------------------------------------------------------------------

///|
fn captures_json(
  tree : @cst.CstTree,
  captures : Map[String, @matcher.Capture],
) -> @json.Json {
  let pairs : Array[(String, String)] = Array()
  for name, capture in captures {
    pairs.push((name, @rewriter.capture_text(capture, tree)))
  }
  pairs.sort_by(fn(a, b) { a.0.compare(b.0) })
  let out : Array[(String, @json.Json)] = Array()
  for pair in pairs {
    out.push((pair.0, mj_str(pair.1)))
  }
  mj_obj(out)
}

///|
pub fn McpServer::tool_search(
  self : McpServer,
  args : @json.Json,
) -> Result[@json.Json, ToolFailure] {
  let paths = match mj_field(args, "paths") {
    Some(value) =>
      match mj_string_array(value) {
        Some(items) => items
        None =>
          return Err(
            tool_failure("INVALID_ARGUMENTS", "`paths` must be an array of strings"),
          )
      }
    None =>
      return Err(tool_failure("INVALID_ARGUMENTS", "`paths` is required"))
  }
  if paths.is_empty() {
    return Err(tool_failure("INVALID_ARGUMENTS", "`paths` must not be empty"))
  }
  let lang_filter = match mj_get_string(args, "lang") {
    Some(name) =>
      match lang_from_name(name) {
        Some(lang) => Some(lang)
        None =>
          return Err(
            tool_failure(
              "INVALID_ARGUMENTS",
              "unknown language \"" + name + "\"",
            ),
          )
      }
    None => None
  }
  let max_matches = mj_get_int(args, "max_matches", 100)
  if max_matches < 1 || max_matches > MCP_MAX_MATCHES {
    return Err(
      tool_failure(
        "INVALID_ARGUMENTS",
        "`max_matches` must be between 1 and 500",
      ),
    )
  }
  let sources = match collect_sources(self, paths, lang_filter) {
    Ok(value) => value
    Err(failure) => return Err(failure)
  }
  let rules = match compile_rules_for_sources(self, args, sources) {
    Ok(value) => value
    Err(failure) => return Err(failure)
  }
  let matches : Array[@json.Json] = Array()
  let mut truncated = false
  for source in sources {
    if matches.length().to_int() >= max_matches.to_int() {
      truncated = true
      break
    }
    let applicable : Array[@matcher.CompiledRule] = Array()
    for rule in rules {
      if rule.language() == source.lang {
        applicable.push(rule)
      }
    }
    if applicable.is_empty() {
      continue
    }
    let tree = self.engine.parse(lang=source.lang, source=source.bytes) catch {
      e => return Err(tool_failure("PARSE_FAILED", Show::to_string(e)))
    }
    let index = @cst.LineIndex::from_bytes(source.bytes)
    for hit in self.engine.search_tree(tree, applicable) {
      if matches.length().to_int() >= max_matches.to_int() {
        truncated = true
        break
      }
      let (start_line, start_col) = index.byte_to_utf16_pos(hit.span.start)
      let (end_line, end_col) = index.byte_to_utf16_pos(hit.span.end)
      matches.push(
        mj_obj([
          ("file", mj_str(source.path)),
          ("rule_id", mj_str(hit.rule_id)),
          ("severity", mj_str(hit.severity.name())),
          ("message", mj_str(hit.message)),
          ("start_line", mj_int32(start_line)),
          ("start_col", mj_int32(start_col)),
          ("end_line", mj_int32(end_line)),
          ("end_col", mj_int32(end_col)),
          ("matched_text", mj_str(hit.text)),
          ("captures", captures_json(tree, hit.captures)),
        ]),
      )
    }
  }
  Ok(
    mj_obj([
      ("matches", mj_arr(matches)),
      ("truncated", mj_bool(truncated)),
      ("files_scanned", mj_int(sources.length())),
    ]),
  )
}

// ---------------------------------------------------------------------------
// Tool 3: sg_tx_preview
// ---------------------------------------------------------------------------

///|
fn rejected_edit_json(rejected : @tx.RejectedEditInfo) -> @json.Json {
  mj_obj([
    ("rule_id", mj_str(rejected.rule_id)),
    ("tier", mj_str(rejected.tier.name())),
    ("start_line", mj_int32(rejected.start_line)),
    ("end_line", mj_int32(rejected.end_line)),
    ("original_snippet", mj_str(rejected.original_snippet)),
    ("attempted_snippet", mj_str(rejected.attempted_snippet)),
    ("reason", mj_str(rejected.reason)),
  ])
}

///|
pub fn McpServer::tool_tx_preview(
  self : McpServer,
  args : @json.Json,
) -> Result[@json.Json, ToolFailure] {
  let paths = match mj_field(args, "paths") {
    Some(value) =>
      match mj_string_array(value) {
        Some(items) => items
        None =>
          return Err(
            tool_failure("INVALID_ARGUMENTS", "`paths` must be an array of strings"),
          )
      }
    None =>
      return Err(tool_failure("INVALID_ARGUMENTS", "`paths` is required"))
  }
  if paths.is_empty() {
    return Err(tool_failure("INVALID_ARGUMENTS", "`paths` must not be empty"))
  }
  let lang_filter = match mj_get_string(args, "lang") {
    Some(name) =>
      match lang_from_name(name) {
        Some(lang) => Some(lang)
        None =>
          return Err(
            tool_failure(
              "INVALID_ARGUMENTS",
              "unknown language \"" + name + "\"",
            ),
          )
      }
    None => None
  }
  let sources = match collect_sources(self, paths, lang_filter) {
    Ok(value) => value
    Err(failure) => return Err(failure)
  }
  if sources.is_empty() {
    return Err(
      tool_failure("INVALID_ARGUMENTS", "no source files matched `paths`"),
    )
  }
  let rules = match compile_rules_for_sources(self, args, sources) {
    Ok(value) => value
    Err(failure) => return Err(failure)
  }
  let max_iterations = mj_get_int(args, "max_iterations", 16)
  if max_iterations < 1 || max_iterations > 32 {
    return Err(
      tool_failure(
        "INVALID_ARGUMENTS",
        "`max_iterations` must be between 1 and 32",
      ),
    )
  }
  let fixpoint_enabled = mj_get_bool(args, "fixpoint", true)
  let type_guard = mj_get_bool(args, "type_guard", false)
  let base = @rewriter.FixpointConfig::default()
  let config : @rewriter.FixpointConfig = {
    ..base,
    max_iterations: if fixpoint_enabled {
      max_iterations
    } else {
      1
    },
    // Tier 1 stays on unconditionally: the MCP write path can never disable it.
    enforce_syntax_guard: true,
    enable_incremental: true,
  }
  let files : Array[(@cst.LangId, String, Bytes)] = Array()
  for source in sources {
    files.push((source.lang, source.path, source.bytes))
  }
  let prepared = if type_guard {
    let oracle = @liwensg_native.MoonCheckOracle::new()
    let guard_cfg : @tx.TypeGuardConfig = {
      enabled: true,
      max_type_checks: 12,
      per_check_timeout_ms: 30_000,
      deny_new_warnings: false,
      proximity_lines: 2,
    }
    self.engine.preview_transaction(
      workspace_root=self.root,
      files~,
      rules~,
      fixpoint=config,
      oracle=oracle,
      type_guard=guard_cfg,
    ) catch {
      e => return Err(tool_failure("PREVIEW_FAILED", Show::to_string(e)))
    }
  } else {
    self.engine.preview_transaction(
      workspace_root=self.root,
      files~,
      rules~,
      fixpoint=config,
    ) catch {
      e => return Err(tool_failure("PREVIEW_FAILED", Show::to_string(e)))
    }
  }
  let certificate = prepared.certificate
  let expected : Map[String, String] = Map([])
  let entries : Array[@json.Json] = Array()
  let mut diff_budget = MCP_MAX_DIFF_BYTES
  let mut diff_truncated = false
  for entry in certificate.entries {
    expected.set(entry.path, entry.before_hash)
    let rejected : Array[@json.Json] = Array()
    for item in entry.rejected_edits {
      rejected.push(rejected_edit_json(item))
    }
    let mut diff = entry.unified_diff
    if diff.length() > diff_budget {
      diff = diff[0:diff_budget].to_owned() + "\n... [diff truncated]\n"
      diff_truncated = true
      diff_budget = 0
    } else {
      diff_budget = diff_budget - diff.length()
    }
    entries.push(
      mj_obj([
        ("path", mj_str(entry.path)),
        ("before_hash", mj_str(entry.before_hash)),
        ("after_hash", mj_str(entry.after_hash)),
        ("applied_count", mj_int32(entry.applied_count)),
        ("rejected_edits", mj_arr(rejected)),
        ("iterations", mj_int32(entry.iterations)),
        ("used_incremental", mj_bool(entry.used_incremental)),
        ("unified_diff", mj_str(diff)),
      ]),
    )
  }
  let tx_id = certificate.tx_id
  self.cache.insert(
    {
      tx_id,
      prepared,
      expected_hashes: expected,
      created_at_nanos: @liwensg_native.now_nanos(),
    },
    @liwensg_native.now_nanos(),
  )
  let expected_json : Array[(String, @json.Json)] = Array()
  for path, hash in expected {
    expected_json.push((path, mj_str(hash)))
  }
  let oracle_name = match certificate.tier2_type_oracle {
    Some(name) => mj_str(name)
    None => mj_null()
  }
  Ok(
    mj_obj([
      ("tx_id", mj_str(tx_id)),
      ("expires_in_sec", mj_int(900)),
      ("tier1_syntax_guard", mj_bool(certificate.tier1_syntax_guard)),
      ("tier2_type_oracle", oracle_name),
      ("tier2_verified", mj_bool(certificate.tier2_verified)),
      ("tier2_checks_used", mj_int32(certificate.tier2_checks_used)),
      ("expected_hashes", mj_obj(expected_json)),
      ("entries", mj_arr(entries)),
      ("diff_truncated", mj_bool(diff_truncated)),
    ]),
  )
}

// ---------------------------------------------------------------------------
// Tool 4: sg_tx_commit
// ---------------------------------------------------------------------------

///|
pub fn McpServer::tool_tx_commit(
  self : McpServer,
  args : @json.Json,
) -> Result[@json.Json, ToolFailure] {
  let tx_id = match mj_get_string(args, "tx_id") {
    Some(value) => value
    None =>
      return Err(tool_failure("INVALID_ARGUMENTS", "`tx_id` is required"))
  }
  let expected_json = match mj_field(args, "expected_hashes") {
    Some(value) => value
    None =>
      return Err(
        tool_failure("INVALID_ARGUMENTS", "`expected_hashes` is required"),
      )
  }
  let expected : Map[String, String] = Map([])
  match expected_json {
    @json.Json::Object(map) =>
      for path, value in map {
        match mj_as_string(value) {
          Some(hash) => expected.set(path, hash)
          None =>
            return Err(
              tool_failure(
                "INVALID_ARGUMENTS",
                "expected hash for \"" + path + "\" must be a string",
              ),
            )
        }
      }
    _ =>
      return Err(
        tool_failure(
          "INVALID_ARGUMENTS",
          "`expected_hashes` must be an object",
        ),
      )
  }
  let allow_partial = mj_get_bool(args, "allow_partial_on_reject", false)
  let draft = match self.cache.get(tx_id) {
    Some(value) => value
    None =>
      return Err(
        tool_failure(
          "TX_NOT_FOUND_OR_EXPIRED",
          "transaction \"" + tx_id + "\" is unknown or older than 15 minutes",
        ),
      )
  }
  let store = @liwensg_native.TxStore::new(self.root) catch {
    e => return Err(tool_failure("IO_FAILED", Show::to_string(e)))
  }
  let result = store.commit(
    draft.prepared,
    allow_partial_on_reject=allow_partial,
    expected_hashes=expected,
  ) catch {
    @tx.TxError::StaleFileConflict(paths~) =>
      return Err(
        tool_failure(
          "CONFLICT_STALE_FILE",
          "files changed since preview: " + paths.join(", "),
        ),
      )
    @tx.TxError::UnacknowledgedRejections(count~) =>
      return Err(
        tool_failure(
          "UNACKNOWLEDGED_REJECTIONS",
          count.to_string() +
          " rejected edit(s) require allow_partial_on_reject=true",
        ),
      )
    @tx.TxError::SandboxViolation(path~) =>
      return Err(
        tool_failure(
          "SANDBOX_VIOLATION",
          "path \"" + path + "\" escapes the workspace sandbox",
        ),
      )
    @tx.TxError::TxNotFoundOrExpired(value) =>
      return Err(
        tool_failure(
          "TX_NOT_FOUND_OR_EXPIRED",
          "transaction \"" + value + "\" is unknown or expired",
        ),
      )
    e => return Err(tool_failure("COMMIT_FAILED", Show::to_string(e)))
  }
  self.cache.remove(tx_id)
  let hashes : Array[(String, @json.Json)] = Array()
  for path, hash in result.new_hashes {
    hashes.push((path, mj_str(hash)))
  }
  let cert_path = match @liwensg_native.realpath_or_empty(
    result.certificate_path,
  ) {
    "" => result.certificate_path
    abs => self.sandbox.relative(abs)
  }
  Ok(
    mj_obj([
      ("committed", mj_bool(true)),
      ("tx_id", mj_str(result.tx_id)),
      ("cert_path", mj_str(cert_path)),
      ("new_hashes", mj_obj(hashes)),
      ("files_written", mj_int32(result.files_written)),
    ]),
  )
}

// ---------------------------------------------------------------------------
// Tool 5: sg_tx_rollback
// ---------------------------------------------------------------------------

///|
fn valid_tx_id(tx_id : String) -> Bool {
  if tx_id == "" || tx_id.contains("/") || tx_id.contains("\\") {
    return false
  }
  if tx_id == "." || tx_id == ".." || tx_id.contains("..") {
    return false
  }
  true
}

///|
pub fn McpServer::tool_tx_rollback(
  self : McpServer,
  args : @json.Json,
) -> Result[@json.Json, ToolFailure] {
  let tx_id = match mj_get_string(args, "tx_id") {
    Some(value) => value
    None =>
      return Err(tool_failure("INVALID_ARGUMENTS", "`tx_id` is required"))
  }
  if !valid_tx_id(tx_id) {
    return Err(
      tool_failure(
        "INVALID_ARGUMENTS",
        "`tx_id` must be a bare transaction id, not a path",
      ),
    )
  }
  let force = mj_get_bool(args, "force", false)
  let store = @liwensg_native.TxStore::new(self.root) catch {
    e => return Err(tool_failure("IO_FAILED", Show::to_string(e)))
  }
  let result = store.rollback(tx_id, force~) catch {
    @tx.TxError::TxNotFoundOrExpired(value) =>
      return Err(
        tool_failure(
          "TX_NOT_FOUND_OR_EXPIRED",
          "transaction \"" + value + "\" is unknown or expired",
        ),
      )
    @tx.TxError::HashMismatchOnRollback(path~, expected~, actual~) =>
      return Err(
        tool_failure(
          "HASH_MISMATCH_ON_ROLLBACK",
          "file \"" +
          path +
          "\" expected " +
          expected +
          " but found " +
          actual +
          " (pass force=true to override the pre-image check)",
        ),
      )
    @tx.TxError::SandboxViolation(path~) =>
      return Err(
        tool_failure(
          "SANDBOX_VIOLATION",
          "path \"" + path + "\" escapes the workspace sandbox",
        ),
      )
    e => return Err(tool_failure("ROLLBACK_FAILED", Show::to_string(e)))
  }
  let restored : Array[@json.Json] = Array()
  for file in result.restored_files {
    restored.push(mj_str(file))
  }
  let verified : Array[(String, @json.Json)] = Array()
  for path, hash in result.verified_hashes {
    verified.push((path, mj_str(hash)))
  }
  Ok(
    mj_obj([
      ("rolled_back", mj_bool(true)),
      ("tx_id", mj_str(result.tx_id)),
      ("restored_files", mj_arr(restored)),
      ("verified_hashes", mj_obj(verified)),
    ]),
  )
}

// ---------------------------------------------------------------------------
// Dispatch
// ---------------------------------------------------------------------------

///|
pub fn McpServer::call_tool(
  self : McpServer,
  name : String,
  args : @json.Json,
) -> Result[@json.Json, ToolFailure] {
  match name {
    "sg_dump_cst" => self.tool_dump_cst(args)
    "sg_search" => self.tool_search(args)
    "sg_tx_preview" => self.tool_tx_preview(args)
    "sg_tx_commit" => self.tool_tx_commit(args)
    "sg_tx_rollback" => self.tool_tx_rollback(args)
    _ =>
      Err(
        tool_failure(
          "TOOL_NOT_FOUND",
          "unknown tool \"" + name + "\"",
        ),
      )
  }
}
