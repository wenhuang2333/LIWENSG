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

// Protocol-level tests: every assertion goes through the same newline-delimited
// JSON-RPC string interface the stdio transport uses.

///|
fn pt_parse(text : String) -> @json.Json {
  @json.parse(text) catch {
    _ => abort("invalid JSON: " + text)
  }
}

///|
fn pt_field(json : @json.Json, key : String) -> @json.Json {
  match json {
    @json.Json::Object(map) =>
      match map.get(key) {
        Some(value) => value
        None => abort("missing key " + key + " in " + json.stringify())
      }
    _ => abort("expected object while reading " + key)
  }
}

///|
fn pt_string(json : @json.Json) -> String {
  match json {
    @json.Json::String(value) => value
    _ => abort("expected string in " + json.stringify())
  }
}

///|
fn pt_bool(json : @json.Json) -> Bool {
  match json {
    @json.Json::True => true
    @json.Json::False => false
    _ => abort("expected boolean in " + json.stringify())
  }
}

///|
fn pt_array(json : @json.Json) -> Array[@json.Json] {
  match json {
    @json.Json::Array(items) => items
    _ => abort("expected array in " + json.stringify())
  }
}

///|
fn pt_temp_root(tag : String) -> String {
  let dir =
    "/tmp/liwensg_mcp_" + tag + "_" + @liwensg_native.now_nanos().to_string()
  @liwensg_native.ensure_dir(dir) catch {
    _ => abort("cannot create " + dir)
  }
  dir
}

///|
fn pt_write(root : String, name : String, text : String) -> Unit {
  let path = @liwensg_native.path_join(root, name)
  @liwensg_native.ensure_dir(@liwensg_native.path_dirname(path)) catch {
    _ => abort("cannot create parent of " + path)
  }
  @liwensg_native.atomic_write_text(
    path,
    text,
    "mcp-test-" + @liwensg_native.now_nanos().to_string(),
  ) catch {
    _ => abort("cannot write " + path)
  }
}

///|
fn pt_read(root : String, name : String) -> String {
  @liwensg_native.read_text_file(@liwensg_native.path_join(root, name)) catch {
    _ => abort("cannot read " + name)
  }
}

///|
fn pt_server(root : String) -> @liwensg_mcp.McpServer {
  match @liwensg_mcp.McpServer::new(root) {
    Ok(server) => server
    Err(message) => abort("server init failed: " + message)
  }
}

///|
fn pt_request(
  server : @liwensg_mcp.McpServer,
  id : Int,
  rpc_method : String,
  params : String,
) -> @json.Json raise {
  let line =
    "{\"jsonrpc\":\"2.0\",\"id\":" +
    id.to_string() +
    ",\"method\":\"" +
    rpc_method +
    "\",\"params\":" +
    params +
    "}"
  let response = match server.handle_line(line) {
    Some(value) => value
    None => abort("expected a response for " + rpc_method)
  }
  if response.contains("\n") {
    abort("JSON-RPC response must be a single line")
  }
  let json = pt_parse(response)
  assert_eq(pt_string(pt_field(json, "jsonrpc")), "2.0")
  json
}

///|
fn pt_tool(
  server : @liwensg_mcp.McpServer,
  id : Int,
  name : String,
  args : String,
) -> @json.Json raise {
  let params =
    "{\"name\":\"" + name + "\",\"arguments\":" + args + "}"
  let json = pt_request(server, id, "tools/call", params)
  match pt_field(json, "result") {
    @json.Json::Object(_) => pt_field(json, "result")
    _ => abort("missing tool result")
  }
}

///|
fn pt_payload(result : @json.Json) -> @json.Json raise {
  let content = pt_array(pt_field(result, "content"))
  assert_true(content.length() > 0)
  let text = pt_string(pt_field(content[0], "text"))
  pt_parse(text)
}

///|
fn pt_error_code(result : @json.Json) -> String raise {
  assert_true(pt_bool(pt_field(result, "isError")))
  let payload = pt_payload(result)
  pt_string(pt_field(pt_field(payload, "error"), "code"))
}

///|
fn pt_moon_repo(tag : String) -> String {
  let root = pt_temp_root(tag)
  pt_write(root, "moon.mod", "name = \"example/mcp-e2e\"\nversion = \"0.1.0\"\n")
  pt_write(root, "moon.pkg", "")
  root
}

///|
test "initialize and tools/list expose the five documented tools" {
  let root = pt_temp_root("list")
  let server = pt_server(root)
  let init = pt_request(
    server,
    1,
    "initialize",
    "{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{},\"clientInfo\":{\"name\":\"test\",\"version\":\"1\"}}",
  )
  let init_result = pt_field(init, "result")
  assert_eq(
    pt_string(pt_field(init_result, "protocolVersion")),
    "2024-11-05",
  )
  assert_eq(
    pt_string(pt_field(pt_field(init_result, "serverInfo"), "name")),
    "liwensg-mcp",
  )
  assert_true(
    pt_field(pt_field(init_result, "capabilities"), "tools")
    is @json.Json::Object(_),
  )
  // A notification must not produce a response line.
  assert_true(
    server.handle_line("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}")
    is None,
  )
  let list = pt_field(pt_request(server, 2, "tools/list", "{}"), "result")
  let tools = pt_array(pt_field(list, "tools"))
  assert_eq(tools.length(), 5)
  let names : Array[String] = Array()
  for tool in tools {
    names.push(pt_string(pt_field(tool, "name")))
    let schema = pt_field(tool, "inputSchema")
    assert_eq(pt_string(pt_field(schema, "type")), "object")
    assert_true(pt_field(schema, "required") is @json.Json::Array(_))
  }
  let expected : Array[String] = [
    "sg_dump_cst", "sg_search", "sg_tx_preview", "sg_tx_commit",
    "sg_tx_rollback",
  ]
  assert_eq(names.length(), expected.length())
  for i = 0; i < names.length(); i = i + 1 {
    assert_eq(names[i], expected[i])
  }
  let pong = pt_request(server, 3, "ping", "{}")
  assert_true(pt_field(pong, "result") is @json.Json::Object(_))
}

///|
test "unknown method and parse errors use JSON-RPC error codes" {
  let root = pt_temp_root("errors")
  let server = pt_server(root)
  let unknown = pt_request(server, 1, "no/such/method", "{}")
  let error = pt_field(unknown, "error")
  match pt_field(error, "code") {
    @json.Json::Number(value, ..) => assert_eq(value, -32601.0)
    _ => abort("expected numeric error code")
  }
  let parse_error = match server.handle_line("{not json") {
    Some(value) => pt_parse(value)
    None => abort("expected a parse error response")
  }
  match pt_field(pt_field(parse_error, "error"), "code") {
    @json.Json::Number(value, ..) => assert_eq(value, -32700.0)
    _ => abort("expected numeric error code")
  }
  let missing_tool = pt_request(
    server,
    2,
    "tools/call",
    "{\"name\":\"sg_nope\",\"arguments\":{}}",
  )
  assert_eq(pt_error_code(pt_field(missing_tool, "result")), "TOOL_NOT_FOUND")
}

///|
test "sg_dump_cst returns error_count, cst_sexp and nodes" {
  let root = pt_temp_root("dump")
  let server = pt_server(root)
  let result = pt_tool(
    server,
    1,
    "sg_dump_cst",
    "{\"lang\":\"moonbit\",\"code\":\"Array::new()\",\"is_expr\":true}",
  )
  assert_true(!pt_bool(pt_field(result, "isError")))
  let payload = pt_payload(result)
  match pt_field(payload, "error_count") {
    @json.Json::Number(value, ..) => assert_eq(value, 0.0)
    _ => abort("expected numeric error_count")
  }
  assert_true(pt_string(pt_field(payload, "cst_sexp")).contains("call_expr"))
  let nodes = pt_array(pt_field(payload, "nodes"))
  assert_true(nodes.length() > 0)
  let first = nodes[0]
  assert_eq(pt_string(pt_field(first, "kind")), "expression")
  assert_true(pt_field(first, "span") is @json.Json::Array(_))
  assert_true(pt_bool(pt_field(first, "named")))
}

///|
test "sg_search finds pattern matches with captures" {
  let root = pt_temp_root("search")
  pt_write(root, "a.mbt", "fn f() { let xs = Array::new() }\n")
  pt_write(root, "b.mbt", "fn g() { let ys = Array::new(capacity=4) }\n")
  let server = pt_server(root)
  let result = pt_tool(
    server,
    1,
    "sg_search",
    "{\"paths\":[\".\"],\"lang\":\"moonbit\",\"pattern\":\"Array::new($$$ARGS)\",\"max_matches\":10}",
  )
  assert_true(!pt_bool(pt_field(result, "isError")))
  let payload = pt_payload(result)
  let matches = pt_array(pt_field(payload, "matches"))
  assert_true(matches.length() >= 1)
  assert_true(!pt_bool(pt_field(payload, "truncated")))
  match pt_field(payload, "files_scanned") {
    @json.Json::Number(value, ..) => assert_eq(value, 2.0)
    _ => abort("expected files_scanned")
  }
  for hit in matches {
    assert_eq(
      pt_string(pt_field(hit, "rule_id")).has_prefix("adhoc-pattern-"),
      true,
    )
    assert_true(pt_field(hit, "captures") is @json.Json::Object(_))
  }
}

///|
test "sg_tx_preview -> sg_tx_commit -> sg_tx_rollback full cycle" {
  let root = pt_moon_repo("cycle")
  let original = "fn main {\n  let xs = Array::new()\n  ignore(xs)\n}\n"
  pt_write(root, "main.mbt", original)
  let server = pt_server(root)
  let preview = pt_tool(
    server,
    1,
    "sg_tx_preview",
    "{\"paths\":[\"main.mbt\"],\"lang\":\"moonbit\",\"pattern\":\"Array::new()\",\"rewrite\":\"Array()\",\"type_guard\":true,\"fixpoint\":false}",
  )
  assert_true(!pt_bool(pt_field(preview, "isError")))
  let preview_data = pt_payload(preview)
  let tx_id = pt_string(pt_field(preview_data, "tx_id"))
  assert_true(tx_id.has_prefix("tx-"))
  assert_true(pt_bool(pt_field(preview_data, "tier1_syntax_guard")))
  assert_true(pt_bool(pt_field(preview_data, "tier2_verified")))
  match pt_field(preview_data, "tier2_checks_used") {
    @json.Json::Number(value, ..) => assert_true(value >= 1.0)
    _ => abort("expected tier2_checks_used")
  }
  let entries = pt_array(pt_field(preview_data, "entries"))
  assert_eq(entries.length(), 1)
  assert_true(
    pt_string(pt_field(entries[0], "unified_diff")).contains("+"),
  )
  assert_eq(pt_read(root, "main.mbt"), original)
  // The previewed draft is now cached and can be committed with its hashes.
  let commit = pt_tool(
    server,
    2,
    "sg_tx_commit",
    "{\"tx_id\":\"" +
    tx_id +
    "\",\"expected_hashes\":" +
    pt_field(preview_data, "expected_hashes").stringify() +
    "}",
  )
  assert_true(!pt_bool(pt_field(commit, "isError")))
  let commit_data = pt_payload(commit)
  assert_true(pt_bool(pt_field(commit_data, "committed")))
  assert_eq(
    pt_read(root, "main.mbt"),
    "fn main {\n  let xs = Array()\n  ignore(xs)\n}\n",
  )
  assert_true(pt_field(commit_data, "new_hashes") is @json.Json::Object(_))
  let rollback = pt_tool(
    server,
    3,
    "sg_tx_rollback",
    "{\"tx_id\":\"" + tx_id + "\"}",
  )
  assert_true(!pt_bool(pt_field(rollback, "isError")))
  let rollback_data = pt_payload(rollback)
  assert_true(pt_bool(pt_field(rollback_data, "rolled_back")))
  assert_eq(
    pt_array(pt_field(rollback_data, "restored_files")).length(),
    1,
  )
  assert_eq(pt_read(root, "main.mbt"), original)
}

///|
test "sg_tx_commit refuses stale hashes and expired drafts" {
  let root = pt_moon_repo("stale")
  pt_write(root, "main.mbt", "fn main {\n  let xs = Array::new()\n  ignore(xs)\n}\n")
  let server = pt_server(root)
  let preview = pt_payload(
    pt_tool(
      server,
      1,
      "sg_tx_preview",
      "{\"paths\":[\"main.mbt\"],\"lang\":\"moonbit\",\"pattern\":\"Array::new()\",\"rewrite\":\"Array()\",\"fixpoint\":false}",
    ),
  )
  let tx_id = pt_string(pt_field(preview, "tx_id"))
  let hashes = pt_field(preview, "expected_hashes").stringify()
  // Mutate the file between preview and commit: the optimistic lock must fire.
  pt_write(root, "main.mbt", "fn main { }\n")
  let stale = pt_tool(
    server,
    2,
    "sg_tx_commit",
    "{\"tx_id\":\"" + tx_id + "\",\"expected_hashes\":" + hashes + "}",
  )
  assert_eq(pt_error_code(stale), "CONFLICT_STALE_FILE")
  assert_eq(pt_read(root, "main.mbt"), "fn main { }\n")
  // A forged tx_id must never commit anything.
  let missing = pt_tool(
    server,
    3,
    "sg_tx_commit",
    "{\"tx_id\":\"tx-forged\",\"expected_hashes\":{}}",
  )
  assert_eq(pt_error_code(missing), "TX_NOT_FOUND_OR_EXPIRED")
}

///|
test "path traversal is rejected by the workspace sandbox" {
  let root = pt_temp_root("traversal")
  pt_write(root, "a.mbt", "fn f() { }\n")
  let server = pt_server(root)
  let escape = pt_tool(
    server,
    1,
    "sg_search",
    "{\"paths\":[\"../escape\"],\"pattern\":\"fn f()\"}",
  )
  assert_eq(pt_error_code(escape), "SANDBOX_VIOLATION")
  let escape_preview = pt_tool(
    server,
    2,
    "sg_tx_preview",
    "{\"paths\":[\"/etc/passwd\"],\"pattern\":\"fn f()\"}",
  )
  assert_eq(pt_error_code(escape_preview), "SANDBOX_VIOLATION")
  let bad_rollback = pt_tool(
    server,
    3,
    "sg_tx_rollback",
    "{\"tx_id\":\"../../etc/passwd\"}",
  )
  assert_eq(pt_error_code(bad_rollback), "INVALID_ARGUMENTS")
}

///|
test "session cache expires drafts after 15 minutes and caps at 16" {
  let root = pt_moon_repo("cache")
  pt_write(root, "main.mbt", "fn main {\n  let xs = Array::new()\n  ignore(xs)\n}\n")
  let server = pt_server(root)
  let preview = pt_payload(
    pt_tool(
      server,
      1,
      "sg_tx_preview",
      "{\"paths\":[\"main.mbt\"],\"lang\":\"moonbit\",\"pattern\":\"Array::new()\",\"rewrite\":\"Array()\",\"fixpoint\":false}",
    ),
  )
  let tx_id = pt_string(pt_field(preview, "tx_id"))
  let draft = match server.cache.get(tx_id) {
    Some(value) => value
    None => abort("preview draft was not cached")
  }
  assert_eq(@liwensg_mcp.SESSION_TTL_SEC.to_int(), 900)
  let now = @liwensg_native.now_nanos()
  assert_true(server.cache.get_at(tx_id, now) is Some(_))
  assert_true(
    server.cache.get_at(
      tx_id,
      now + @liwensg_mcp.SESSION_TTL_SEC * 1_000_000_000,
    )
    is None,
  )
  for i = 0; i < 20; i = i + 1 {
    server.cache.insert(
      {
        ..draft,
        tx_id: "tx-fake-" + i.to_string(),
        created_at_nanos: now,
      },
      now,
    )
  }
  assert_true(server.cache.length() <= @liwensg_mcp.SESSION_MAX_DRAFTS)
}
