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
// liwensg-mcp: newline-delimited JSON-RPC 2.0 over stdin/stdout
// ---------------------------------------------------------------------------

///|
fn write_stderr(text : String) -> Unit {
  eprintln(text)
}

///|
fn usage() -> String {
  "usage: liwensg-mcp [--workspace <ROOT>]\n" +
  "  --workspace <ROOT>  sandbox root for every tool path (default: current directory)\n" +
  "  --help              show this message\n"
}

///|
/// Parse `--workspace DIR` / `--workspace=DIR`. Returns `None` after printing
/// an error when the arguments are malformed.
fn parse_workspace(argv : Array[String]) -> String? {
  let mut workspace = ""
  let mut i = 1
  let mut seen = false
  while i < argv.length() {
    let token = argv[i]
    if token == "--help" || token == "-h" {
      write_stderr(usage())
      @env.exit(0)
    } else if token == "--workspace" {
      if i + 1 >= argv.length() {
        write_stderr("liwensg-mcp: --workspace requires a directory\n")
        @env.exit(2)
      }
      workspace = argv[i + 1]
      seen = true
      i = i + 1
    } else if token.has_prefix("--workspace=") {
      workspace = token[12:token.length()].to_owned()
      seen = true
    } else if token == "--" {
      i = i + 1
      continue
    } else {
      write_stderr(
        "liwensg-mcp: unknown argument \"" + token + "\"\n" + usage(),
      )
      @env.exit(2)
    }
    i = i + 1
  }
  if seen {
    Some(workspace)
  } else {
    match @env.current_dir() {
      Some(value) => Some(value)
      None => None
    }
  }
}

///|
async fn main {
  let argv = @env.args()
  let workspace = match parse_workspace(argv) {
    Some(value) => value
    None => {
      write_stderr("liwensg-mcp: cannot determine the current directory\n")
      @env.exit(2)
    }
  }
  let server = match @liwensg_mcp.McpServer::new(workspace) {
    Ok(server) => server
    Err(message) => {
      write_stderr("liwensg-mcp: " + message + "\n")
      @env.exit(2)
    }
  }
  while true {
    let line = @stdio.stdin.text.read_line(include_newline=false) catch {
      _ => break
    }
    match line {
      None => break
      Some(line) =>
        match server.handle_line(line) {
          Some(response) =>
            @stdio.stdout.write(@utf8.encode(response + "\n")[:]) catch {
              _ => break
            }
          None => ()
        }
    }
  }
}
