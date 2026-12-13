///|
fn empty_tree() -> @cst.CstTree {
  let b = @cst.CstBuilder::new(b"", @cst.LangId::Custom("mock"))
  b.open_node("root", "", 0, 0, @cst.FLAG_NAMED)
  b.close_node()
  b.finish()
}

///|
test "template parser recognises single and multi slots" {
  let segs = @rewriter.parse_template("f($A, $$$REST)!")
  assert_eq(segs.length(), 5)
  match segs[0] {
    @rewriter.Lit(text) => assert_eq(text, "f(")
    _ => abort("expected literal")
  }
  match segs[1] {
    @rewriter.Slot(name~, is_multi~) => {
      assert_eq(name, "A")
      assert_false(is_multi)
    }
    _ => abort("expected slot")
  }
  match segs[3] {
    @rewriter.Slot(name~, is_multi~) => {
      assert_eq(name, "REST")
      assert_true(is_multi)
    }
    _ => abort("expected multi slot")
  }
}

///|
test "template parser keeps unknown dollar sequences literal" {
  let segs = @rewriter.parse_template("$ $-$+$x")
  match segs[0] {
    @rewriter.Lit(text) => assert_eq(text, "$ $-$+")
    _ => abort("expected literal")
  }
  match segs[1] {
    @rewriter.Slot(name~, is_multi~) => {
      assert_eq(name, "x")
      assert_false(is_multi)
    }
    _ => abort("expected slot")
  }
}

///|
test "template references are unique and ordered" {
  let refs = @rewriter.template_references("$B($A, $$$ARGS, $A)")
  assert_eq(refs, ["B", "A", "ARGS"])
}

///|
test "render_message interpolates raw captures" {
  let tree = empty_tree()
  let captures : Map[String, @matcher.Capture] = Map([])
  captures.set("X", @matcher.RawText(text="foo"))
  captures.set("ARGS", @matcher.RawMulti(items=["a", "b"]))
  let message = @rewriter.render_message("$X($$$ARGS)", tree, captures)
  assert_eq(message, "foo(a, b)")
}

///|
test "utf8 substring uses character indices and negatives" {
  assert_eq(@rewriter.utf8_substring("héllo", Some(1), Some(3)), "él")
  assert_eq(@rewriter.utf8_substring("abcdef", Some(2), None), "cdef")
  assert_eq(@rewriter.utf8_substring("abcdef", None, Some(-2)), "abcd")
  assert_eq(@rewriter.utf8_substring("abc", Some(2), Some(1)), "")
}

///|
test "transforms evaluate substring and regex replace" {
  let transforms : Map[String, @rule.TransformOp] = Map([])
  transforms.set(
    "T",
    @rule.Substring(source="$X", start_char=Some(1), end_char=Some(3)),
  )
  transforms.set(
    "R",
    @rule.Replace(
      source="$X",
      regex="a+",
      by="A",
      replace_all=true,
    ),
  )
  let base : Map[String, String] = Map([])
  base.set("X", "banana")
  let out = @rewriter.eval_transforms_from(base, transforms)
  assert_eq(out.get("T"), Some("an"))
  assert_eq(out.get("R"), Some("bAnAnA"))
}

///|
test "empty multi slots clean dangling separators" {
  let pieces = ["#derive(Eq, ", "", ")"]
  @rewriter.clean_empty_multi_delimiters(pieces, [true, false, true], [
    false, true, false,
  ])
  assert_eq(pieces.join(""), "#derive(Eq)")
}

///|
test "empty multi slot removes preceding separator with space" {
  let pieces = ["#derive(", "", ", @debug.Debug)"]
  @rewriter.clean_empty_multi_delimiters(pieces, [true, false, true], [
    false, true, false,
  ])
  assert_eq(pieces.join(""), "#derive(@debug.Debug)")
}

///|
test "two empty multi slots collapse to empty call" {
  let pieces = ["f(", "", ", ", "", ")"]
  @rewriter.clean_empty_multi_delimiters(pieces, [
    true, false, true, false, true,
  ], [false, true, false, true, false])
  assert_eq(pieces.join(""), "f()")
}

///|
test "non-empty multi slot keeps separators untouched" {
  let pieces = ["f(", "a, b", ")"]
  @rewriter.clean_empty_multi_delimiters(pieces, [true, false, true], [
    false, true, false,
  ])
  assert_eq(pieces[1], "a, b")
}

///|
test "reindent re-bases continuation lines and normalises CRLF" {
  let raw = "call(\n    inner1,\n      inner2\n)"
  let origins : Array[@rewriter.SlotOrigin] = []
  let rendered = @rewriter.reindent_replacement(
    raw,
    origins,
    "  ",
    @cst.LineEnding::CrLf,
  )
  assert_eq(
    rendered,
    "call(\r\n      inner1,\r\n        inner2\r\n  )",
  )
}

///|
test "reindent strips source indentation captured in slots" {
  let raw = "x = foo\n    bar"
  let origins : Array[@rewriter.SlotOrigin] = [
    { start: 4, end: 20, w_src: 2 },
  ]
  let rendered = @rewriter.reindent_replacement(
    raw,
    origins,
    "",
    @cst.LineEnding::Lf,
  )
  assert_eq(rendered, "x = foo\n  bar")
}
