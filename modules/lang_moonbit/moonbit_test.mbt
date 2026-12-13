///|
fn parse_ok(src : Bytes) -> @cst.CstTree {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let tree = fe.parse_source(src) catch {
    e => abort("parse failed: " + Show::to_string(e))
  }
  @cst.validate_cst_invariants(tree) catch {
    _ => abort("CST invariant violated")
  }
  tree
}

///|
fn has_kind(tree : @cst.CstTree, name : String) -> Bool {
  tree.nodes_of_kind_name(name).length() > 0
}

///|
test "real moonbit code parses with normalized kinds" {
  let src = b"///| doc\n#derive(Debug, Show)\nstruct Point {\n  x : Int\n  y : Int\n}\n\nfn add(a : Int, b : Int) -> Int {\n  a + b\n}\n\nfn main {\n  let p = { x: 1, y: 2 }\n  let s = add(p.x, p.y)\n  s |> println\n}\n"
  let tree = parse_ok(src)
  assert_eq(tree.lang(), @cst.LangId::MoonBit)
  assert_true(has_kind(tree, "source_file"))
  assert_true(has_kind(tree, "fn_decl"))
  assert_true(has_kind(tree, "struct_decl"))
  assert_true(has_kind(tree, "attribute"))
  assert_true(has_kind(tree, "call_expr"))
  assert_true(has_kind(tree, "pipe_expr"))
  assert_true(has_kind(tree, "comment"))
  assert_true(has_kind(tree, "block_expr"))
  assert_eq(tree.error_count(), 0)
}

///|
test "pipe, match, and typed params" {
  let src = b"fn f(x : Int) -> Int {\n  match x {\n    0 => 1\n    n => n |> add(1)\n  }\n}\n"
  let tree = parse_ok(src)
  assert_true(has_kind(tree, "match_expr"))
  assert_true(has_kind(tree, "match_arm"))
  assert_true(has_kind(tree, "pipe_expr"))
  assert_true(has_kind(tree, "param_positional"))
  assert_eq(tree.error_count(), 0)
}

///|
test "chinese comments, emoji and crlf" {
  let src = b"// \xE4\xB8\xAD\xE6\x96\x87\xE6\xB3\xA8\xE9\x87\x8A \xF0\x9F\x98\x80\r\nfn main {\r\n  let x = 1\r\n}\r\n"
  let tree = parse_ok(src)
  assert_eq(tree.error_count(), 0)
  assert_true(has_kind(tree, "comment"))
  let li = tree.line_index()
  assert_eq(li.line_ending(), @cst.LineEnding::CrLf)
  assert_true(li.line_count() >= 4)
  let comment = tree.nodes_of_kind_name("comment")[0]
  assert_true(tree.node_text(comment).contains("中文"))
}

///|
test "utf8 bom is preserved in coordinates" {
  let src = b"\xEF\xBB\xBFfn main {\n  let x = 1\n}\n"
  let tree = parse_ok(src)
  assert_eq(tree.error_count(), 0)
  // The first emitted node starts after the BOM.
  assert_true(tree.root().start() >= 3)
  assert_eq(tree.node_text(0).has_prefix("fn main"), true)
}

///|
test "syntax error recovery still satisfies invariants" {
  let src = b"fn broken( {\n  let = 1 +\n}\n"
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let tree = fe.parse_source(src) catch {
    e => abort("parse failed: " + Show::to_string(e))
  }
  @cst.validate_cst_invariants(tree)
  assert_true(tree.error_count() > 0)
}

///|
/// The upstream `untyped_cst` parser itself is recursive; the JS and wasm
/// runtime stacks cannot build the 200-deep AST. Our lowering is non-recursive
/// and is proven at 300 levels by the core builder test on every backend.
#cfg(any(target="js", target="wasm"))
const DEEP_DEPTH : Int32 = 80

///|
#cfg(not(any(target="js", target="wasm")))
const DEEP_DEPTH : Int32 = 220

///|
test "deeply nested expressions are stack safe" {
  let sb = StringBuilder()
  for _ in 0..<DEEP_DEPTH {
    sb.write_string("(")
  }
  sb.write_string("x")
  for _ in 0..<DEEP_DEPTH {
    sb.write_string(")")
  }
  let code = "fn deep() -> Unit {\n  let y = " + sb.to_string() + "\n}\n"
  let tree = parse_ok(@utf8.encode(code))
  assert_eq(tree.error_count(), 0)
  assert_true(tree.node_count() > 160)
}

///|
test "mbtx script parses" {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let src = b"let x = 1\nlet y = x + 1\n"
  let tree = fe.parse_mbtx(src) catch {
    e => abort("mbtx parse failed: " + Show::to_string(e))
  }
  @cst.validate_cst_invariants(tree)
  assert_eq(tree.lang(), @cst.LangId::MoonBit)
  assert_eq(tree.error_count(), 0)
}

///|
test "expression fragment shortcut" {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let tree = @cst.FrontendAdapter::parse_fragment(
    fe,
    b"a + b * c",
    @cst.FragmentHint::Expr,
  ).unwrap()
  @cst.validate_cst_invariants(tree)
  assert_true(has_kind(tree, "binary_expr"))
  assert_eq(tree.error_count(), 0)
}

///|
test "frontend metadata" {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  assert_eq(@cst.FrontendAdapter::lang_id(fe), @cst.LangId::MoonBit)
  assert_eq(@cst.FrontendAdapter::extensions(fe).length(), 2)
  assert_eq(@cst.FrontendAdapter::context_wrappers(fe).length(), 9)
  assert_eq(@cst.FrontendAdapter::is_trivia_kind(fe, "comment"), true)
  assert_eq(@cst.FrontendAdapter::is_trivia_kind(fe, "identifier"), false)
  assert_eq(@cst.FrontendAdapter::lex_spec(fe).default_expando(), '$')
}
