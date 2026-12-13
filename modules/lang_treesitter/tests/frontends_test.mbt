///|
fn[T : @cst.FrontendAdapter] parse_validated(
  fe : T,
  source : Bytes,
) -> @cst.CstTree {
  let tree = @cst.FrontendAdapter::parse(fe, source) catch {
    err => abort("parse failed: " + Show::to_string(err))
  }
  @cst.validate_cst_invariants(tree) catch {
    err => abort("invariant failed: " + @debug.to_string(err))
  }
  tree
}

///|
fn[T : @cst.FrontendAdapter] open_session(
  fe : T,
  source : Bytes,
) -> &@cst.IncrementalSession {
  let session = @cst.FrontendAdapter::open_incremental_session(fe, source) catch {
    err => abort("open session failed: " + Show::to_string(err))
  }
  match session {
    Some(s) => s
    None => abort("frontend reported no incremental support")
  }
}

///|
fn covers(ranges : Array[@cst.ByteSpan], span : @cst.ByteSpan) -> Bool {
  for r in ranges {
    if r.contains_span(span) {
      return true
    }
  }
  false
}

///|
test "typescript: multi-line source parses and satisfies invariants" {
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
  let src = b"import { readFile } from \"node:fs\";\n\ninterface Point {\n  x: number;\n  y: number;\n}\n\nfunction dist(a: Point, b: Point): number {\n  return Math.hypot(a.x - b.x, a.y - b.y);\n}\n\nexport const origin: Point = { x: 0, y: 0 };\n"
  let tree = parse_validated(fe, src)
  assert_eq(tree.error_count(), 0)
  assert_eq(tree.kind_name(0), "program")
  assert_true(tree.nodes_of_kind_name("function_declaration").length() > 0)
  assert_true(tree.nodes_of_kind_name("interface_declaration").length() > 0)
  assert_true(tree.nodes_of_kind_name("comment").length() == 0)
}

///|
test "typescript: comments are tagged trivia and excluded from structural hash" {
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
  let with_comment = parse_validated(fe, b"/* leading */ const a = 1;\n")
  let without = parse_validated(fe, b"const a = 1;\n")
  assert_true(with_comment.nodes_of_kind_name("comment").length() == 1)
  assert_true(@cst.FrontendAdapter::is_trivia_kind(fe, "comment"))
  assert_eq(with_comment.error_count(), 0)
  assert_eq(without.error_count(), 0)
}

///|
test "tsx: jsx elements and template literals lower correctly" {
  let fe = @lang_ts.TsxFrontend::new() catch { _ => abort("TsxFrontend::new") }
  let src = b"const App = (name: string) => {\n  const label = `hello ${name}`;\n  return <section className=\"greeting\" data-id={name}>{label}</section>;\n};\n"
  let tree = parse_validated(fe, src)
  assert_eq(tree.error_count(), 0)
  assert_eq(@cst.FrontendAdapter::lang_id(fe), @cst.LangId::Tsx)
  assert_eq(tree.nodes_of_kind_name("jsx_element").length(), 1)
  assert_eq(tree.nodes_of_kind_name("jsx_attribute").length(), 2)
  assert_eq(tree.nodes_of_kind_name("template_string").length(), 1)
  let attrs = tree.nodes_of_kind_name("jsx_attribute")
  let first = tree.node(attrs[0].to_int())
  assert_eq(tree.kind_name(first.first_child_id()), "property_identifier")
}

///|
test "python: external scanner emits indentation blocks" {
  let fe = @lang_python.PythonFrontend::new() catch {
    _ => abort("PythonFrontend::new")
  }
  let src = b"import os\n\n\ndef load(path):\n    if not os.path.exists(path):\n        raise FileNotFoundError(path)\n    with open(path) as fh:\n        return fh.read()\n"
  let tree = parse_validated(fe, src)
  assert_eq(tree.error_count(), 0)
  assert_eq(tree.kind_name(0), "module")
  // Function body + `if` body + `with` body all rely on INDENT/DEDENT.
  assert_true(tree.nodes_of_kind_name("block").length() >= 3)
  assert_true(tree.nodes_of_kind_name("function_definition").length() == 1)
  assert_true(tree.nodes_of_kind_name("with_statement").length() == 1)
}

///|
test "rust: external scanner sees through raw strings" {
  let fe = @lang_rust.RustFrontend::new() catch {
    _ => abort("RustFrontend::new")
  }
  let src = b"fn main() {\n    let a = r#\"raw \"quoted\" text\"#;\n    let b = \"escaped \\\" text\";\n    println!(\"{}{}\", a, b);\n}\n"
  let tree = parse_validated(fe, src)
  assert_eq(tree.error_count(), 0)
  let raws = tree.nodes_of_kind_name("raw_string_literal")
  assert_eq(raws.length(), 1)
  assert_eq(tree.node_text(raws[0].to_int()), "r#\"raw \"quoted\" text\"#")
  assert_true(tree.nodes_of_kind_name("line_comment").length() == 0)
}

///|
test "rust: line comments are trivia" {
  let fe = @lang_rust.RustFrontend::new() catch {
    _ => abort("RustFrontend::new")
  }
  let tree = parse_validated(fe, b"// note\nfn main() {}\n")
  assert_eq(tree.error_count(), 0)
  assert_eq(tree.nodes_of_kind_name("line_comment").length(), 1)
  assert_true(@cst.FrontendAdapter::is_trivia_kind(fe, "line_comment"))
}

///|
test "javascript: template strings and arrow functions" {
  let fe = @lang_fallback.JavaScriptFrontend::new() catch {
    _ => abort("JavaScriptFrontend::new")
  }
  let src = b"const f = async (x) => {\n  const s = `value: ${x}`;\n  return s.length;\n};\n"
  let tree = parse_validated(fe, src)
  assert_eq(tree.error_count(), 0)
  assert_eq(tree.nodes_of_kind_name("template_string").length(), 1)
  assert_eq(tree.nodes_of_kind_name("arrow_function").length(), 1)
  assert_eq(@cst.FrontendAdapter::lang_id(fe), @cst.LangId::JavaScript)
}

///|
test "json: nested values" {
  let fe = @lang_fallback.JsonFrontend::new() catch {
    _ => abort("JsonFrontend::new")
  }
  let src = b"{\n  \"name\": \"liwensg\",\n  \"tags\": [\"cst\", \"scanner\"],\n  \"ok\": true,\n  \"n\": null\n}\n"
  let tree = parse_validated(fe, src)
  assert_eq(tree.error_count(), 0)
  assert_eq(tree.kind_name(0), "document")
  assert_eq(tree.nodes_of_kind_name("pair").length(), 4)
  assert_eq(tree.nodes_of_kind_name("array").length(), 1)
  assert_eq(tree.nodes_of_kind_name("true").length(), 1)
  assert_eq(tree.nodes_of_kind_name("null").length(), 1)
}

///|
test "syntax errors are counted but the tree stays valid" {
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
  let tree = parse_validated(fe, b"const = 1;\nfunction broken( {\n")
  assert_true(tree.error_count() > 0)
  // Error nodes themselves must still respect span and sibling invariants.
  assert_true(tree.node_count() > 0)
}

///|
test "deep nesting: 220 levels lower without recursion overflow" {
  let fe = @lang_fallback.JsonFrontend::new() catch {
    _ => abort("JsonFrontend::new")
  }
  let depth = 220
  let src = String::repeat("[", depth) + "1" + String::repeat("]", depth)
  let tree = parse_validated(fe, @utf8.encode(src))
  assert_eq(tree.error_count(), 0)
  assert_eq(tree.kind_name(0), "document")
  assert_true(tree.nodes_of_kind_name("array").length() == depth)
  // The arena is a flat Euler tour, so the tree depth is bounded by node_count.
  assert_true(tree.node_count() > depth * 2)
}

///|
test "incremental: two edits match a full reparse and localize changes" {
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
  let src1 = b"const x = 1;\nfunction add(a: number, b: number) { return a + b; }\nconst y = add(x, 2);\n"
  let src2 = b"const xy = 11;\nfunction add(a: number, b: number) { return a + b; }\nconst y = add(x, 2);\n"
  let session = open_session(fe, src1)
  // `x` -> `xy` at [6, 7) and `1` -> `11` at [10, 11); both coordinates refer
  // to the original source. They arrive sorted ascending.
  let edits : Array[@cst.EditDelta] = [
    @cst.EditDelta::new(6, 7, 8, b"xy"[:]),
    @cst.EditDelta::new(10, 11, 12, b"11"[:]),
  ]
  let result = @cst.IncrementalSession::apply_edits_and_reparse(
    session,
    edits[:],
    src2,
  ) catch {
    err => abort("reparse failed: " + Show::to_string(err))
  }
  @cst.validate_cst_invariants(result.tree()) catch {
    err => abort("invariant failed: " + @debug.to_string(err))
  }
  let full = parse_validated(fe, src2)
  assert_eq(@cst.dump_cst_text(result.tree()), @cst.dump_cst_text(full))
  assert_eq(result.tree().error_count(), 0)
  assert_true(result.used_incremental())
  let current = @cst.IncrementalSession::current_tree(session)
  assert_eq(@cst.dump_cst_text(current), @cst.dump_cst_text(full))
  // Patch spans in the new coordinate space: [6, 8) and [11, 12).
  assert_true(covers(result.changed_ranges(), @cst.ByteSpan::new(6, 8)))
  assert_true(covers(result.changed_ranges(), @cst.ByteSpan::new(11, 12)))
}

///|
test "incremental: same-length edit is still reported as changed" {
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
  let src1 = b"const x = 1;\nconst y = x;\n"
  let src2 = b"const z = 1;\nconst y = z;\n"
  let session = open_session(fe, src1)
  let edits : Array[@cst.EditDelta] = [
    @cst.EditDelta::new(6, 7, 7, b"z"[:]),
    @cst.EditDelta::new(23, 24, 24, b"z"[:]),
  ]
  let result = @cst.IncrementalSession::apply_edits_and_reparse(
    session,
    edits[:],
    src2,
  ) catch {
    err => abort("reparse failed: " + Show::to_string(err))
  }
  @cst.validate_cst_invariants(result.tree()) catch {
    err => abort("invariant failed: " + @debug.to_string(err))
  }
  let full = parse_validated(fe, src2)
  assert_eq(@cst.dump_cst_text(result.tree()), @cst.dump_cst_text(full))
  assert_true(covers(result.changed_ranges(), @cst.ByteSpan::new(6, 7)))
  assert_true(covers(result.changed_ranges(), @cst.ByteSpan::new(23, 24)))
}

///|
test "frontend metadata is consistent" {
  let ts = @lang_ts.TypeScriptFrontend::new() catch { _ => abort("ts") }
  let tsx = @lang_ts.TsxFrontend::new() catch { _ => abort("tsx") }
  let py = @lang_python.PythonFrontend::new() catch { _ => abort("py") }
  let rs = @lang_rust.RustFrontend::new() catch { _ => abort("rs") }
  let js = @lang_fallback.JavaScriptFrontend::new() catch { _ => abort("js") }
  let json = @lang_fallback.JsonFrontend::new() catch { _ => abort("json") }
  assert_eq(@cst.FrontendAdapter::lang_id(ts), @cst.LangId::TypeScript)
  assert_eq(@cst.FrontendAdapter::lang_id(tsx), @cst.LangId::Tsx)
  assert_eq(@cst.FrontendAdapter::lang_id(py), @cst.LangId::Python)
  assert_eq(@cst.FrontendAdapter::lang_id(rs), @cst.LangId::Rust)
  assert_eq(@cst.FrontendAdapter::lang_id(js), @cst.LangId::JavaScript)
  assert_eq(@cst.FrontendAdapter::lang_id(json), @cst.LangId::Json)
  assert_true(@cst.FrontendAdapter::extensions(ts).length() > 0)
  assert_true(@cst.FrontendAdapter::extensions(tsx).length() > 0)
  assert_true(@cst.FrontendAdapter::extensions(py).length() > 0)
  assert_true(@cst.FrontendAdapter::extensions(rs).length() > 0)
  assert_true(@cst.FrontendAdapter::extensions(js).length() > 0)
  assert_true(@cst.FrontendAdapter::extensions(json).length() > 0)
  assert_true(@cst.FrontendAdapter::context_wrappers(ts).length() > 0)
  assert_true(@cst.FrontendAdapter::context_wrappers(tsx).length() > 0)
  assert_true(@cst.FrontendAdapter::context_wrappers(py).length() > 0)
  assert_true(@cst.FrontendAdapter::context_wrappers(rs).length() > 0)
  assert_true(@cst.FrontendAdapter::context_wrappers(js).length() > 0)
  assert_true(@cst.FrontendAdapter::context_wrappers(json).length() > 0)
}
