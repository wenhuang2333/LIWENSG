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
// Spec-compliant JSON-RPC 2.0 / MCP stdio protocol
// ---------------------------------------------------------------------------
//
// `colmugx/mcp@0.22.0` was evaluated first. Its stdio transport rejects the
// standard MCP handshake unless the client supplies non-standard
// `_meta["io.modelcontextprotocol/protocolVersion"]` and
// `_meta["io.modelcontextprotocol/clientCapabilities"]` fields on
// `initialize` / `tools/list`. That is incompatible with mainstream MCP
// clients, so this module implements the documented JSON-RPC 2.0 methods
// directly: `initialize`, `notifications/initialized`, `ping`, `tools/list`
// and `tools/call`, with one JSON object per line on stdin/stdout.

///|
pub const MCP_PROTOCOL_VERSION : String = "2024-11-05"

///|
pub const MCP_SERVER_NAME : String = "liwensg-mcp"

///|
fn rpc_result(id : @json.Json, result : @json.Json) -> String {
  mj_obj([
    ("jsonrpc", mj_str("2.0")),
    ("id", id),
    ("result", result),
  ]).stringify()
}

///|
fn rpc_error(id : @json.Json, code : Int, message : String) -> String {
  mj_obj([
    ("jsonrpc", mj_str("2.0")),
    ("id", id),
    (
      "error",
      mj_obj([("code", mj_int(code)), ("message", mj_str(message))]),
    ),
  ]).stringify()
}

///|
fn tool_result(id : @json.Json, payload : @json.Json, is_error : Bool) -> String {
  rpc_result(
    id,
    mj_obj([
      (
        "content",
        mj_arr([
          mj_obj([
            ("type", mj_str("text")),
            ("text", mj_str(payload.stringify(indent=2))),
          ]),
        ]),
      ),
      ("isError", mj_bool(is_error)),
    ]),
  )
}

// ---------------------------------------------------------------------------
// tools/list descriptors
// ---------------------------------------------------------------------------

///|
fn schema_string() -> @json.Json {
  mj_obj([("type", mj_str("string"))])
}

///|
fn schema_string_enum(values : Array[String]) -> @json.Json {
  let items : Array[@json.Json] = Array()
  for value in values {
    items.push(mj_str(value))
  }
  mj_obj([("type", mj_str("string")), ("enum", mj_arr(items))])
}

///|
fn schema_bool(default : Bool) -> @json.Json {
  mj_obj([("type", mj_str("boolean")), ("default", mj_bool(default))])
}

///|
fn schema_int(minimum : Int, maximum : Int, default : Int) -> @json.Json {
  mj_obj([
    ("type", mj_str("integer")),
    ("minimum", mj_int(minimum)),
    ("maximum", mj_int(maximum)),
    ("default", mj_int(default)),
  ])
}

///|
fn schema_strings(min_items : Int) -> @json.Json {
  mj_obj([
    ("type", mj_str("array")),
    ("items", schema_string()),
    ("minItems", mj_int(min_items)),
  ])
}

///|
fn schema_paths() -> @json.Json {
  schema_strings(1)
}

///|
fn schema_object_free() -> @json.Json {
  mj_obj([("type", mj_str("object"))])
}

///|
fn schema_hashes() -> @json.Json {
  mj_obj([
    ("type", mj_str("object")),
    ("additionalProperties", schema_string()),
  ])
}

///|
fn input_schema(required : Array[String], properties : Array[(String, @json.Json)]) -> @json.Json {
  let required_json : Array[@json.Json] = Array()
  for key in required {
    required_json.push(mj_str(key))
  }
  mj_obj([
    ("type", mj_str("object")),
    ("required", mj_arr(required_json)),
    ("properties", mj_obj(properties)),
    ("additionalProperties", mj_bool(false)),
  ])
}

///|
fn tool_descriptor(
  name : String,
  description : String,
  schema : @json.Json,
) -> @json.Json {
  mj_obj([
    ("name", mj_str(name)),
    ("description", mj_str(description)),
    ("inputSchema", schema),
  ])
}

///|
fn lang_enum() -> @json.Json {
  schema_string_enum(["moonbit", "ts", "tsx", "python", "rust", "js", "json"])
}

///|
fn strictness_enum() -> @json.Json {
  let value = schema_string_enum(["cst", "smart", "ast", "relaxed", "signature"])
  match value {
    @json.Json::Object(map) => {
      map.set("default", mj_str("smart"))
      value
    }
    _ => value
  }
}

///|
pub fn tool_descriptors() -> @json.Json {
  let dump = tool_descriptor(
    "sg_dump_cst",
    "Parse a source fragment and return its concrete syntax tree (kind/field/span/named), eliminating node-name hallucination.",
    input_schema(
      ["lang", "code"],
      [
        ("lang", lang_enum()),
        (
          "code",
          mj_obj([
            ("type", mj_str("string")),
            ("maxLength", mj_int(65536)),
          ]),
        ),
        ("is_expr", schema_bool(false)),
        ("include_trivia", schema_bool(false)),
      ],
    ),
  )
  let search = tool_descriptor(
    "sg_search",
    "Read-only structural multi-file search by ast-grep pattern or rule JSON.",
    input_schema(
      ["paths"],
      [
        ("paths", schema_paths()),
        ("lang", schema_string()),
        ("pattern", schema_string()),
        ("rule", schema_object_free()),
        ("strictness", strictness_enum()),
        ("max_matches", schema_int(1, 500, 100)),
      ],
    ),
  )
  let preview = tool_descriptor(
    "sg_tx_preview",
    "In-memory multi-file transaction preview with Tier 1 syntax and optional Tier 2 type guards. Nothing is written to disk.",
    input_schema(
      ["paths"],
      [
        ("paths", schema_paths()),
        ("lang", schema_string()),
        ("pattern", schema_string()),
        ("rewrite", schema_string()),
        ("rule", schema_object_free()),
        ("rules_preset", schema_string_enum(["builtin:moonbit-1.0"])),
        ("strictness", strictness_enum()),
        ("fixpoint", schema_bool(true)),
        ("max_iterations", schema_int(1, 32, 16)),
        ("type_guard", schema_bool(false)),
      ],
    ),
  )
  let commit = tool_descriptor(
    "sg_tx_commit",
    "Atomically write a previewed transaction after verifying every file hash (multi-file optimistic lock).",
    input_schema(
      ["tx_id", "expected_hashes"],
      [
        ("tx_id", schema_string()),
        ("expected_hashes", schema_hashes()),
        ("allow_partial_on_reject", schema_bool(false)),
      ],
    ),
  )
  let rollback = tool_descriptor(
    "sg_tx_rollback",
    "Restore a committed transaction bit-for-bit from its PatchCertificate.",
    input_schema(
      ["tx_id"],
      [
        ("tx_id", schema_string()),
        ("force", schema_bool(false)),
      ],
    ),
  )
  mj_obj([
    ("tools", mj_arr([dump, search, preview, commit, rollback])),
  ])
}

// ---------------------------------------------------------------------------
// Message handling
// ---------------------------------------------------------------------------

///|
fn initialize_result(params : @json.Json) -> @json.Json {
  let version = match mj_get_string(params, "protocolVersion") {
    Some(value) => value
    None => MCP_PROTOCOL_VERSION
  }
  mj_obj([
    ("protocolVersion", mj_str(version)),
    (
      "capabilities",
      mj_obj([
        (
          "tools",
          mj_obj([("listChanged", mj_bool(false))]),
        ),
      ]),
    ),
    (
      "serverInfo",
      mj_obj([
        ("name", mj_str(MCP_SERVER_NAME)),
        ("version", mj_str(@tx.ENGINE_VERSION)),
      ]),
    ),
  ])
}

///|
fn handle_tools_call(
  server : McpServer,
  id : @json.Json,
  params : @json.Json,
) -> String {
  let name = match mj_get_string(params, "name") {
    Some(value) => value
    None => return rpc_error(id, -32602, "Invalid params: missing tool name")
  }
  let args = match mj_field(params, "arguments") {
    Some(value) =>
      match value {
        @json.Json::Object(_) => value
        _ => mj_obj(Array())
      }
    None => mj_obj(Array())
  }
  match server.call_tool(name, args) {
    Ok(payload) => tool_result(id, payload, false)
    Err(failure) =>
      tool_result(
        id,
        mj_obj([
          (
            "error",
            mj_obj([
              ("code", mj_str(failure.code)),
              ("message", mj_str(failure.message)),
            ]),
          ),
        ]),
        true,
      )
  }
}

///|
fn handle_request(server : McpServer, json : @json.Json, id : @json.Json) -> String {
  let method_name = match mj_get_string(json, "method") {
    Some(value) => value
    None => return rpc_error(id, -32600, "Invalid Request: missing method")
  }
  match method_name {
    "initialize" =>
      rpc_result(
        id,
        initialize_result(
          match mj_field(json, "params") {
            Some(value) => value
            None => mj_obj(Array())
          },
        ),
      )
    "ping" => rpc_result(id, mj_obj(Array()))
    "tools/list" => rpc_result(id, tool_descriptors())
    "tools/call" =>
      handle_tools_call(
        server,
        id,
        match mj_field(json, "params") {
          Some(value) => value
          None => mj_obj(Array())
        },
      )
    _ => rpc_error(id, -32601, "Method not found: " + method_name)
  }
}

///|
/// Handle one newline-delimited JSON-RPC message. Returns the response line
/// (without a trailing newline), or `None` for notifications and blank lines.
pub fn McpServer::handle_line(self : McpServer, line : String) -> String? {
  let text = line.trim().to_owned()
  if text == "" {
    return None
  }
  let json = @json.parse(text) catch {
    _ => return Some(rpc_error(mj_null(), -32700, "Parse error"))
  }
  match json {
    @json.Json::Object(_) => ()
    _ => return Some(rpc_error(mj_null(), -32600, "Invalid Request"))
  }
  let id = match mj_field(json, "id") {
    Some(value) => value
    None => return None
  }
  match mj_get_string(json, "method") {
    Some("notifications/initialized") => return None
    _ => ()
  }
  Some(handle_request(self, json, id))
}
