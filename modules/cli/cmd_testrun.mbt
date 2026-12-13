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
priv struct RuleFixture {
  rule_id : String
  config : @rule.RuleConfig
  valid : Array[String]
  invalid : Array[(String, String?)]
}

///|
fn json_field(json : @json.Json, key : String) -> @json.Json? {
  match json {
    @json.Json::Object(map) => map.get(key)
    _ => None
  }
}

///|
fn json_string_of(json : @json.Json) -> String? {
  match json {
    @json.Json::String(value) => Some(value)
    _ => None
  }
}

///|
fn json_array_of(json : @json.Json) -> Array[@json.Json]? {
  match json {
    @json.Json::Array(items) => Some(items)
    _ => None
  }
}

///|
fn json_strings(json : @json.Json) -> Array[String] {
  let out : Array[String] = Array()
  match json_array_of(json) {
    Some(items) =>
      for item in items {
        match json_string_of(item) {
          Some(value) => out.push(value)
          None => ()
        }
      }
    None => ()
  }
  out
}

///|
fn json_invalid_cases(json : @json.Json) -> Array[(String, String?)] {
  let out : Array[(String, String?)] = Array()
  match json_array_of(json) {
    Some(items) =>
      for item in items {
        match item {
          @json.Json::String(value) => out.push((value, None))
          @json.Json::Object(_) => {
            let input = match json_field(item, "input") {
              Some(value) => json_string_of(value)
              None => None
            }
            let output = match json_field(item, "output") {
              Some(value) => json_string_of(value)
              None => None
            }
            match input {
              Some(code) => out.push((code, output))
              None => ()
            }
          }
          _ => ()
        }
      }
    None => ()
  }
  out
}

///|
/// Parse a raw JSON document into a fixture. Returns `None` when the document
/// is a plain rule without embedded `valid` / `invalid` cases.
fn fixture_of_json(
  json : @json.Json,
  builtin_rules : Map[String, @rule.RuleConfig],
) -> Result[RuleFixture?, String] {
  let id = match json_field(json, "id") {
    Some(value) => json_string_of(value)
    None => None
  }
  let has_valid = json_field(json, "valid") is Some(_)
  let has_invalid = json_field(json, "invalid") is Some(_)
  if id is None || (!has_valid && !has_invalid) {
    return Ok(None)
  }
  let rule_id = match id {
    Some(value) => value
    None => ""
  }
  let config = match json_field(json, "rule") {
    Some(rule_json) =>
      @rule.RuleConfig::from_json(rule_json) catch {
        e =>
          return Err(
            "invalid rule in fixture " + rule_id + ": " + Show::to_string(e),
          )
      }
    None =>
      match builtin_rules.get(rule_id) {
        Some(config) => config
        None =>
          return Err(
            "fixture " +
            rule_id +
            " has no `rule` object and does not match a builtin rule id",
          )
      }
  }
  let valid = match json_field(json, "valid") {
    Some(value) => json_strings(value)
    None => Array()
  }
  let invalid = match json_field(json, "invalid") {
    Some(value) => json_invalid_cases(value)
    None => Array()
  }
  Ok(Some({ rule_id, config, valid, invalid, }))
}

///|
fn builtin_config_map() -> Map[String, @rule.RuleConfig] {
  let out : Map[String, @rule.RuleConfig] = Map([])
  for config in @liwensg_rulesets.builtin_moonbit_1_0_rules() {
    out.set(config.id, config)
  }
  out
}

///|
fn builtin_fixtures() -> Array[RuleFixture] {
  let by_id = builtin_config_map()
  let out : Array[RuleFixture] = Array()
  for test_case in @liwensg_rulesets.builtin_moonbit_1_0_test_cases() {
    let config = match by_id.get(test_case.rule_id) {
      Some(value) => value
      None => continue
    }
    let invalid : Array[(String, String?)] = Array()
    for item in test_case.invalid {
      invalid.push((item.input, item.output))
    }
    out.push({
      rule_id: test_case.rule_id,
      config,
      valid: test_case.valid,
      invalid,
    })
  }
  out
}

///|
fn fixture_files(envelope : @json.Json) -> Array[@json.Json] {
  match envelope {
    @json.Json::Array(items) => items
    _ => [envelope]
  }
}

///|
fn load_fixture_file(
  path : String,
  builtin_rules : Map[String, @rule.RuleConfig],
) -> Result[Array[RuleFixture], String] {
  let text = @liwensg_native.read_text_file(path) catch {
    e => return Err("cannot read " + path + ": " + Show::to_string(e))
  }
  let json = if path.has_suffix(".json") {
    @json.parse(text) catch {
      e => return Err("malformed JSON in " + path + ": " + e.to_string())
    }
  } else {
    @liwensg_yaml.rule_yaml_to_json(text) catch {
      e => return Err("malformed YAML in " + path + ": " + Show::to_string(e))
    }
  }
  let out : Array[RuleFixture] = Array()
  for item in fixture_files(json) {
    match fixture_of_json(item, builtin_rules) {
      Ok(Some(fixture)) => out.push(fixture)
      Ok(None) => ()
      Err(message) => return Err(message)
    }
  }
  Ok(out)
}

///|
fn collect_fixture_files(dir : String) -> Result[Array[String], String] {
  let out : Array[String] = Array()
  let names = @liwensg_native.list_dir(dir) catch {
    e => return Err("cannot read " + dir + ": " + Show::to_string(e))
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
      match collect_fixture_files(path) {
        Ok(sub) =>
          for item in sub {
            out.push(item)
          }
        Err(message) => return Err(message)
      }
    } else if path.has_suffix(".yaml") ||
      path.has_suffix(".yml") ||
      path.has_suffix(".json") {
      out.push(path)
    }
  }
  Ok(out)
}

///|
fn rule_fixpoint_config(config : @rule.RuleConfig) -> @rewriter.FixpointConfig {
  let base = @rewriter.FixpointConfig::default()
  match config.fixpoint {
    Some(policy) => {
      let max_iterations = match policy.max_iterations {
        Some(value) => value
        None => base.max_iterations
      }
      let enforce = match policy.enforce_syntax_guard {
        Some(value) => value
        None => base.enforce_syntax_guard
      }
      { ..base, max_iterations, enforce_syntax_guard: enforce, }
    }
    None => base
  }
}

///|
/// Execute one fixture. Returns human-readable failure lines.
fn run_fixture(engine : @engine.Engine, fixture : RuleFixture) -> Array[String] {
  let failures : Array[String] = Array()
  let match_cases : Array[String] = Array()
  for item in fixture.invalid {
    match_cases.push(item.0)
  }
  let nonmatch_cases : Array[(String, String?)] = Array()
  for code in fixture.valid {
    nonmatch_cases.push((code, None))
  }
  let report = engine.verify_rule(
    fixture.config,
    valid_cases=match_cases,
    invalid_cases=nonmatch_cases,
  ) catch {
    e => {
      failures.push("verification error: " + Show::to_string(e))
      return failures
    }
  }
  for failure in report.failures {
    failures.push(
      "case #" +
      failure.case_index.to_string() +
      (if failure.valid_case {
        " (expected match): "
      } else {
        " (expected no match): "
      }) +
      failure.reason,
    )
  }
  // Exact fix-output check for invalid cases that declare an expected output.
  let compiled = engine.compile_rule(fixture.config) catch {
    e => {
      failures.push("compile error: " + Show::to_string(e))
      return failures
    }
  }
  for item in fixture.invalid {
    let (input, expected) = item
    match expected {
      Some(want) => {
        let outcome = engine.rewrite_bytes(
          lang=fixture.config.language,
          source=@utf8.encode(input),
          rules=[compiled],
          config=rule_fixpoint_config(fixture.config),
        ) catch {
          e => {
            failures.push("rewrite error: " + Show::to_string(e))
            continue
          }
        }
        let got = @utf8.decode_lossy(outcome.output_bytes[:])
        if got != want {
          failures.push(
            "fix output mismatch for input `" +
            input.trim().to_owned() +
            "`: expected `" +
            want.trim().to_owned() +
            "`, got `" +
            got.trim().to_owned() +
            "`",
          )
        }
      }
      None => ()
    }
  }
  failures
}

///|
fn append_fixtures(
  target : Array[RuleFixture],
  source : Array[RuleFixture],
) -> Unit {
  for fixture in source {
    target.push(fixture)
  }
}

///|
pub fn cmd_test(args : CliArgs, root : String) -> CliOutcome {
  let spec = match args.rules {
    Some(value) => value
    None => return fail_out(2, "liwensg: " + usage_for("test"))
  }
  let engine = match build_engine() {
    Ok(engine) => engine
    Err(message) => return fail_out(2, "liwensg: " + message)
  }
  let fixtures : Array[RuleFixture] = Array()
  if spec == "builtin:moonbit-1.0" || spec == "moonbit-1.0" {
    append_fixtures(fixtures, builtin_fixtures())
  } else if spec.has_prefix("builtin:") {
    return fail_out(
      2,
      "liwensg: builtin ruleset \"" + spec + "\" has no embedded test fixtures",
    )
  } else {
    let abs = if @liwensg_native.path_is_absolute(spec) {
      @liwensg_native.lexical_normalize(spec)
    } else {
      @liwensg_native.lexical_normalize(@liwensg_native.path_join(root, spec))
    }
    let files : Array[String] = Array()
    if @liwensg_native.is_directory(abs) {
      match collect_fixture_files(abs) {
        Ok(found) =>
          for file in found {
            files.push(file)
          }
        Err(message) => return fail_out(2, "liwensg: " + message)
      }
    } else if @liwensg_native.file_exists(abs) {
      files.push(abs)
    } else {
      return fail_out(2, "liwensg: rules path does not exist: " + spec)
    }
    let by_id = builtin_config_map()
    for file in files {
      match load_fixture_file(file, by_id) {
        Ok(found) => append_fixtures(fixtures, found)
        Err(message) => return fail_out(2, "liwensg: " + message)
      }
    }
  }
  if fixtures.is_empty() {
    return ok_out("liwensg: no test fixtures found in " + spec + "\n")
  }
  let buf = StringBuilder()
  let mut passed = 0
  let mut failed = 0
  let mut case_count = 0
  for fixture in fixtures {
    case_count = case_count + fixture.valid.length() + fixture.invalid.length()
    let failures = run_fixture(engine, fixture)
    if failures.is_empty() {
      passed = passed + 1
      buf.write_string(
        "PASS " +
        fixture.rule_id +
        " (" +
        fixture.valid.length().to_string() +
        " valid, " +
        fixture.invalid.length().to_string() +
        " invalid)\n",
      )
    } else {
      failed = failed + 1
      buf.write_string("FAIL " + fixture.rule_id + "\n")
      for failure in failures {
        buf.write_string("  - " + failure + "\n")
      }
    }
  }
  buf.write_string(
    "summary: " +
    passed.to_string() +
    " passed, " +
    failed.to_string() +
    " failed, " +
    case_count.to_string() +
    " case(s)\n",
  )
  let output = buf.to_string()
  if failed == 0 {
    ok_out(output)
  } else {
    outcome(1, output, "")
  }
}
