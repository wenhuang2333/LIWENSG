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
fn node_flags_text(flags : UInt32) -> String {
  let parts : Array[String] = Array()
  if (flags & @cst.FLAG_NAMED) != 0U {
    parts.push("NAMED")
  }
  if (flags & @cst.FLAG_TRIVIA) != 0U {
    parts.push("TRIVIA")
  }
  if (flags & @cst.FLAG_ERROR) != 0U {
    parts.push("ERROR")
  }
  if (flags & @cst.FLAG_MISSING) != 0U {
    parts.push("MISSING")
  }
  if (flags & @cst.FLAG_LEAF) != 0U {
    parts.push("LEAF")
  }
  if parts.is_empty() {
    "-"
  } else {
    parts.join("|")
  }
}

///|
fn escape_preview_text(text : String, limit : Int) -> String {
  let buf = StringBuilder()
  let mut count = 0
  for ch in text {
    if count >= limit {
      buf.write_string("...")
      break
    }
    if ch == '\n' {
      buf.write_string("\\n")
    } else if ch == '\r' {
      buf.write_string("\\r")
    } else if ch == '\t' {
      buf.write_string("\\t")
    } else if ch == '"' {
      buf.write_string("\\\"")
    } else {
      buf.write_char(ch)
    }
    count = count + 1
  }
  buf.to_string()
}

///|
/// Render the unified CST with `kind`, `field`, `ByteSpan`, `flags` and
/// `subtree_end` for every node. Trivia is elided unless `include_trivia`.
pub fn render_cst_dump(tree : @cst.CstTree, include_trivia : Bool) -> String {
  let buf = StringBuilder()
  buf.write_string(
    "// " +
    tree.node_count().to_string() +
    " node(s), " +
    tree.error_count().to_string() +
    " parse error(s)\n",
  )
  let n = tree.node_count().to_int()
  let ends : Array[Int32] = Array()
  let mut i = 0
  let mut depth = 0
  while i < n {
    let node = tree.node(i)
    let trivia = node.is_trivia()
    if include_trivia || !trivia {
      for _ in 0..<depth {
        buf.write_string("  ")
      }
      let field = tree.field_name(i)
      if field != "" {
        buf.write_string(field)
        buf.write_string(": ")
      }
      buf.write_string(tree.kind_name(i))
      buf.write_string(" [")
      buf.write_string(node.start().to_string())
      buf.write_string("..")
      buf.write_string(node.end().to_string())
      buf.write_string(") subtree_end=")
      buf.write_string(node.subtree_end().to_string())
      buf.write_string(" flags=")
      buf.write_string(node_flags_text(node.flags()))
      if node.first_child_id() == @cst.NO_NODE {
        buf.write_string(" \"")
        buf.write_string(escape_preview_text(tree.node_text(i), 40))
        buf.write_string("\"")
      }
      buf.write_string("\n")
    }
    if node.first_child_id() != @cst.NO_NODE {
      ends.push(node.subtree_end())
      depth = depth + 1
    }
    i = i + 1
    while !ends.is_empty() && i >= ends[ends.length() - 1].to_int() {
      let _ = ends.pop()
      depth = depth - 1
    }
  }
  buf.to_string()
}

///|
fn read_dump_source(
  root : String,
  args : CliArgs,
) -> Result[Bytes, CliOutcome] {
  match args.file {
    Some(path) => {
      let sandbox = @liwensg_native.PathSandbox::new(root) catch {
        e => return Err(fail_out(2, "liwensg: " + Show::to_string(e)))
      }
      let bytes = sandbox.read_bytes(path) catch {
        e => return Err(fail_out(2, "liwensg: " + Show::to_string(e)))
      }
      Ok(bytes)
    }
    None =>
      match args.code {
        Some(code) => Ok(@utf8.encode(code))
        None => Err(fail_out(2, "liwensg: " + usage_for("dump")))
      }
  }
}

///|
pub fn cmd_dump(args : CliArgs, root : String) -> CliOutcome {
  let source = match read_dump_source(root, args) {
    Ok(bytes) => bytes
    Err(outcome) => return outcome
  }
  let lang = match args.lang {
    Some(name) =>
      match lang_from_name(name) {
        Some(lang) => lang
        None => return fail_out(2, "liwensg: unknown language \"" + name + "\"")
      }
    None =>
      match args.file {
        Some(path) =>
          match detect_language_by_extension(path) {
            Some(lang) => lang
            None =>
              return fail_out(
                2,
                "liwensg: cannot infer language from \"" + path + "\"; pass -l",
              )
          }
        None => return fail_out(2, "liwensg: dump requires -l <LANG>")
      }
  }
  let engine = match build_engine() {
    Ok(engine) => engine
    Err(message) => return fail_out(2, "liwensg: " + message)
  }
  let tree = if args.expr {
    engine.parse_fragment(lang~, source~, hint=@cst.FragmentHint::Expr) catch {
      e => return fail_out(2, "liwensg: " + Show::to_string(e))
    }
  } else {
    engine.parse(lang~, source~) catch {
      e => return fail_out(2, "liwensg: " + Show::to_string(e))
    }
  }
  ok_out(render_cst_dump(tree, args.trivia))
}
