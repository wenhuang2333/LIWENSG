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
fn abi_json(text : String) -> @json.Json {
  @json.parse(text) catch {
    _ => abort("invalid JSON: " + text)
  }
}

///|
fn abi_get(json : @json.Json, key : String) -> @json.Json {
  match json {
    @json.Json::Object(map) =>
      match map.get(key) {
        Some(value) => value
        None => abort("missing key " + key)
      }
    _ => abort("expected object")
  }
}

///|
fn abi_as_string(json : @json.Json) -> String {
  match json {
    @json.Json::String(value) => value
    _ => abort("expected string")
  }
}

///|
fn abi_as_bool(json : @json.Json) -> Bool {
  match json {
    @json.Json::True => true
    @json.Json::False => false
    _ => abort("expected boolean")
  }
}

///|
fn abi_as_array(json : @json.Json) -> Array[@json.Json] {
  match json {
    @json.Json::Array(items) => items
    _ => abort("expected array")
  }
}

///|
test "abi_list_languages returns all seven languages with extension metadata" {
  let doc = abi_json(abi_list_languages())
  assert_true(abi_as_bool(abi_get(doc, "ok")))
  let languages = abi_as_array(abi_get(abi_get(doc, "data"), "languages"))
  assert_eq(languages.length(), 7)
  for item in languages {
    assert_true(abi_as_string(abi_get(item, "id")) != "")
    assert_true(abi_as_string(abi_get(item, "name")) != "")
    assert_true(abi_as_array(abi_get(item, "extensions")).length() > 0)
    ignore(abi_as_bool(abi_get(item, "incremental_supported")))
  }
}

///|
test "abi_list_presets exposes all six playground starters" {
  let doc = abi_json(abi_list_presets())
  assert_true(abi_as_bool(abi_get(doc, "ok")))
  let presets = abi_as_array(abi_get(abi_get(doc, "data"), "presets"))
  assert_eq(presets.length(), 6)
  let ids : Array[String] = Array()
  for preset in presets {
    ids.push(abi_as_string(abi_get(preset, "id")))
    assert_true(abi_as_string(abi_get(preset, "title")) != "")
    assert_true(abi_as_string(abi_get(preset, "source")) != "")
    assert_true(abi_as_string(abi_get(preset, "rule_or_pattern")) != "")
  }
  assert_eq(ids[0], "moonbit-1-0-migration")
  assert_eq(ids[5], "polyglot-memo-trail")
}

///|
test "abi_dump_cst returns nodes for a MoonBit expression" {
  let doc = abi_json(
    abi_dump_cst(
      "{\"lang\":\"moonbit\",\"source\":\"Array::new()\",\"is_expr\":true}",
    ),
  )
  assert_true(abi_as_bool(abi_get(doc, "ok")))
  let data = abi_get(doc, "data")
  assert_eq(
    abi_as_string(abi_get(data, "cst_sexp")).contains("call_expr"),
    true,
  )
  let nodes = abi_as_array(abi_get(data, "nodes"))
  assert_true(nodes.length() > 0)
  match abi_get(data, "error_count") {
    @json.Json::Number(value, ..) => assert_eq(value, 0.0)
    _ => abort("expected numeric error_count")
  }
}

///|
test "abi_search reports matches plus visited-node stats" {
  let doc = abi_json(
    abi_search(
      "{\"lang\":\"moonbit\",\"source\":\"fn f() { let xs = Array::new() }\",\"pattern\":\"Array::new($$$A)\"}",
    ),
  )
  assert_true(abi_as_bool(abi_get(doc, "ok")))
  let data = abi_get(doc, "data")
  assert_eq(abi_as_array(abi_get(data, "matches")).length(), 1)
  let stats = abi_get(data, "stats")
  match abi_get(stats, "nodes_visited") {
    @json.Json::Number(value, ..) => assert_true(value > 0.0)
    _ => abort("expected nodes_visited")
  }
}

///|
test "abi_rewrite returns output, diff, traces and certificate" {
  let doc = abi_json(
    abi_rewrite(
      "{\"lang\":\"moonbit\",\"source\":\"fn f() { let xs = Array::new() }\",\"pattern\":\"Array::new($$$A)\",\"rewrite\":\"Array($$$A)\",\"fixpoint\":true}",
    ),
  )
  assert_true(abi_as_bool(abi_get(doc, "ok")))
  let data = abi_get(doc, "data")
  assert_eq(
    abi_as_string(abi_get(data, "output")),
    "fn f() { let xs = Array() }",
  )
  assert_true(abi_as_string(abi_get(data, "unified_diff")).contains("+fn f()"))
  assert_eq(abi_as_string(abi_get(data, "stop_reason")), "converged")
  assert_eq(abi_as_array(abi_get(data, "applied_edits")).length(), 1)
  assert_true(abi_as_array(abi_get(data, "traces")).length() >= 1)
  let certificate = abi_json(abi_as_string(abi_get(data, "certificate_json")))
  assert_true(abi_as_bool(abi_get(certificate, "tier1_syntax_guard")))
  assert_true(abi_as_string(abi_get(certificate, "before_hash")) != "")
}

///|
test "every playground preset rewrites without an ABI error" {
  let presets = abi_as_array(
    abi_get(abi_get(abi_json(abi_list_presets()), "data"), "presets"),
  )
  for preset in presets {
    let id = abi_as_string(abi_get(preset, "id"))
    let lang = abi_as_string(abi_get(preset, "lang"))
    let source = abi_as_string(abi_get(preset, "source"))
    let request = wj_obj([
      ("preset_id", wj_str(id)),
      ("lang", wj_str(lang)),
      ("source", wj_str(source)),
    ]).stringify()
    let doc = abi_json(abi_rewrite(request))
    if !abi_as_bool(abi_get(doc, "ok")) {
      abort("preset " + id + " failed: " + doc.stringify())
    }
    let data = abi_get(doc, "data")
    assert_true(abi_as_string(abi_get(data, "stop_reason")) != "")
    assert_true(abi_as_array(abi_get(data, "traces")).length() >= 1)
  }
}

///|
test "invalid JSON and unknown languages use the error envelope" {
  let bad = abi_json(abi_search("{not json"))
  assert_true(!abi_as_bool(abi_get(bad, "ok")))
  assert_eq(
    abi_as_string(abi_get(abi_get(bad, "error"), "code")),
    "INVALID_JSON",
  )
  let unknown = abi_json(abi_dump_cst("{\"lang\":\"cobol\",\"source\":\"x\"}"))
  assert_true(!abi_as_bool(abi_get(unknown, "ok")))
  assert_eq(
    abi_as_string(abi_get(abi_get(unknown, "error"), "code")),
    "UNKNOWN_LANGUAGE",
  )
  let missing = abi_json(abi_rewrite("{\"lang\":\"moonbit\",\"source\":\"x\"}"))
  assert_eq(
    abi_as_string(abi_get(abi_get(missing, "error"), "code")),
    "MISSING_FIELD",
  )
}
