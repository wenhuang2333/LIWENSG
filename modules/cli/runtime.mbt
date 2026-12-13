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
/// Hard upper bound on files scanned by one CLI invocation.
pub const CLI_MAX_FILES : Int32 = 20_000

///|
/// One file selected for scanning / rewriting.
pub(all) struct SourceFile {
  path : String
  lang : @cst.LangId
  bytes : Bytes
}

///|
/// Build an engine with every bundled frontend registered.
pub fn build_engine() -> Result[@engine.Engine, String] {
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
/// Resolve a documented language id (`moonbit`, `ts`, `python`, ...).
pub fn lang_from_name(name : String) -> @cst.LangId? {
  match @cst.LangId::from_name(name) {
    @cst.LangId::Custom(_) => None
    lang => Some(lang)
  }
}

///|
pub fn strictness_from_name(name : String) -> @rule.MatchStrictness? {
  @rule.MatchStrictness::from_name(name)
}

///|
fn ext_is_rule_file(path : String) -> Bool {
  path.has_suffix(".yaml") ||
  path.has_suffix(".yml") ||
  path.has_suffix(".json")
}

///|
fn collect_rule_files(dir : String) -> Result[Array[String], String] {
  let out : Array[String] = Array()
  let names = @liwensg_native.list_dir(dir) catch {
    e =>
      return Err(
        "cannot read rules directory " + dir + ": " + Show::to_string(e),
      )
  }
  names.sort()
  for name in names {
    if name == "." ||
      name == ".." ||
      name == ".git" ||
      name == "_build" ||
      name == ".mooncakes" {
      continue
    }
    let path = @liwensg_native.path_join(dir, name)
    if @liwensg_native.is_directory(path) {
      match collect_rule_files(path) {
        Ok(sub) =>
          for item in sub {
            out.push(item)
          }
        Err(msg) => return Err(msg)
      }
    } else if ext_is_rule_file(path) {
      out.push(path)
    }
  }
  Ok(out)
}

///|
fn parse_json_rules(
  text : String,
  path : String,
) -> Result[Array[@rule.RuleConfig], String] {
  let json = @json.parse(text) catch {
    e => return Err("malformed JSON in " + path + ": " + e.to_string())
  }
  let configs : Array[@rule.RuleConfig] = Array()
  match json {
    @json.Json::Array(items) =>
      for item in items {
        let config = @rule.RuleConfig::from_json(item) catch {
          e => return Err("invalid rule in " + path + ": " + Show::to_string(e))
        }
        configs.push(config)
      }
    _ => {
      let config = @rule.RuleConfig::from_json(json) catch {
        e => return Err("invalid rule in " + path + ": " + Show::to_string(e))
      }
      configs.push(config)
    }
  }
  Ok(configs)
}

///|
fn load_rule_file(path : String) -> Result[Array[@rule.RuleConfig], String] {
  let text = @liwensg_native.read_text_file(path) catch {
    e => return Err("cannot read rule file " + path + ": " + Show::to_string(e))
  }
  if path.has_suffix(".json") {
    parse_json_rules(text, path)
  } else {
    let configs = @liwensg_yaml.parse_rules_yaml(text) catch {
      e => return Err("invalid YAML in " + path + ": " + Show::to_string(e))
    }
    Ok(configs)
  }
}

///|
/// Load a `--rules` argument: a `builtin:<id>` name, a single rule file, or a
/// directory recursively searched for `.yaml` / `.yml` / `.json` files.
pub fn load_rules_spec(
  spec : String,
  workspace_root : String,
) -> Result[Array[@rule.RuleConfig], String] {
  if spec.has_prefix("builtin:") {
    match @liwensg_rulesets.lookup_builtin_ruleset(spec) {
      Some(configs) => Ok(configs)
      None => Err("unknown builtin ruleset \"" + spec + "\"")
    }
  } else {
    let abs = if @liwensg_native.path_is_absolute(spec) {
      @liwensg_native.lexical_normalize(spec)
    } else {
      @liwensg_native.lexical_normalize(
        @liwensg_native.path_join(workspace_root, spec),
      )
    }
    if @liwensg_native.is_directory(abs) {
      match collect_rule_files(abs) {
        Ok(files) => {
          let out : Array[@rule.RuleConfig] = Array()
          for file in files {
            match load_rule_file(file) {
              Ok(configs) =>
                for config in configs {
                  out.push(config)
                }
              Err(msg) => return Err(msg)
            }
          }
          Ok(out)
        }
        Err(msg) => Err(msg)
      }
    } else if @liwensg_native.file_exists(abs) {
      load_rule_file(abs)
    } else {
      Err("rules path does not exist: " + spec)
    }
  }
}

///|
fn target_matches_dir(rel : String, dir_rel : String) -> Bool {
  if dir_rel == "" {
    true
  } else {
    rel == dir_rel || @liwensg_native.has_path_prefix(rel, dir_rel)
  }
}

///|
/// When `-l` is explicit, files carrying a different recognised extension are
/// skipped so a directory target never tries to parse a TypeScript file as
/// MoonBit (or vice versa). Files with unknown extensions are still included so
/// unusual layouts can be forced explicitly.
fn explicit_lang_accepts(path : String, lang : @cst.LangId) -> Bool {
  match detect_language_by_extension(path) {
    None => true
    Some(detected) => detected == lang
  }
}

///|
/// Collect the text files selected by the positional targets, honouring
/// `.gitignore`, `--no-ignore` and `--glob` exactly like the shared walker.
pub fn collect_sources(
  workspace_root : String,
  args : CliArgs,
) -> Result[Array[SourceFile], String] {
  let explicit_lang = match args.lang {
    Some(name) =>
      match lang_from_name(name) {
        Some(lang) => Some(lang)
        None => return Err("unknown language \"" + name + "\"")
      }
    None => None
  }
  let sandbox = @liwensg_native.PathSandbox::new(workspace_root) catch {
    e =>
      return Err(
        "invalid workspace " + workspace_root + ": " + Show::to_string(e),
      )
  }
  let target_specs = if args.targets.is_empty() { ["."] } else { args.targets }
  let file_targets : Array[String] = Array()
  let dir_targets : Array[String] = Array()
  for target in target_specs {
    let abs = sandbox.resolve(target) catch {
      e => return Err("invalid path \"" + target + "\": " + Show::to_string(e))
    }
    let rel = sandbox.relative(abs)
    if @liwensg_native.is_directory(abs) {
      dir_targets.push(rel)
    } else {
      file_targets.push(rel)
    }
  }
  let out : Array[SourceFile] = Array()
  let seen : Map[String, Bool] = Map([])
  // Explicit file arguments always win over ignore rules.
  for rel in file_targets {
    let lang = match explicit_lang {
      Some(lang) =>
        if explicit_lang_accepts(rel, lang) {
          Some(lang)
        } else {
          None
        }
      None => detect_language_by_extension(rel)
    }
    let source = sandbox.read_source(rel) catch {
      e => return Err("cannot read " + rel + ": " + Show::to_string(e))
    }
    match lang {
      Some(lang) =>
        match source {
          Some(bytes) =>
            if !seen.contains(rel) {
              seen.set(rel, true)
              out.push({ path: rel, lang, bytes, })
            }
          None => ()
        }
      None => ()
    }
  }
  let options : @liwensg_native.WalkOptions = {
    respect_gitignore: !args.no_ignore,
    include_globs: args.globs,
    exclude_globs: Array(),
    use_default_ignores: true,
    max_file_bytes: @liwensg_native.DEFAULT_MAX_FILE_BYTES,
  }
  let walker = @liwensg_native.WorkspaceWalker::new(sandbox, options~)
  let walked = walker.walk() catch {
    e => return Err("workspace walk failed: " + Show::to_string(e))
  }
  for file in walked {
    if out.length() >= CLI_MAX_FILES {
      return Err(
        "too many files (limit " +
        CLI_MAX_FILES.to_string() +
        "); narrow the target paths",
      )
    }
    let mut selected = dir_targets.is_empty()
    for dir_rel in dir_targets {
      if target_matches_dir(file.path, dir_rel) {
        selected = true
        break
      }
    }
    if !selected || seen.contains(file.path) {
      continue
    }
    let source = sandbox.read_source(file.path) catch {
      e => return Err("cannot read " + file.path + ": " + Show::to_string(e))
    }
    match source {
      Some(bytes) => {
        let lang = match explicit_lang {
          Some(lang) =>
            if explicit_lang_accepts(file.path, lang) {
              Some(lang)
            } else {
              None
            }
          None => detect_language_by_extension(file.path)
        }
        match lang {
          Some(lang) => {
            seen.set(file.path, true)
            out.push({ path: file.path, lang, bytes, })
          }
          None => ()
        }
      }
      None => ()
    }
  }
  out.sort_by(fn(a, b) {
    let mut i = 0
    let limit = if a.path.length() < b.path.length() {
      a.path.length()
    } else {
      b.path.length()
    }
    while i < limit &&
          a.path.get_char(i).unwrap() == b.path.get_char(i).unwrap() {
      i = i + 1
    }
    if i < a.path.length() && i < b.path.length() {
      a.path.get_char(i).unwrap().to_int() -
      b.path.get_char(i).unwrap().to_int()
    } else {
      a.path.length() - b.path.length()
    }
  })
  Ok(out)
}

///|
/// Extension-based language detection shared by every CLI command. The engine
/// is not needed here because the mapping is stable and documented.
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
