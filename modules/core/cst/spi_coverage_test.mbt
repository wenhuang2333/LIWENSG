///|
/// Coverage for `LangId` name / from_name across every language.
test "coverage: LangId name and from_name" {
  let cases : Array[(@cst.LangId, String)] = [
    (@cst.LangId::MoonBit, "moonbit"),
    (@cst.LangId::TypeScript, "typescript"),
    (@cst.LangId::Tsx, "tsx"),
    (@cst.LangId::Python, "python"),
    (@cst.LangId::Rust, "rust"),
    (@cst.LangId::JavaScript, "javascript"),
    (@cst.LangId::Json, "json"),
  ]
  for pair in cases {
    let (lang, name) = pair
    assert_eq(lang.name(), name)
    assert_eq(@cst.LangId::from_name(name), lang)
  }
  assert_eq(@cst.LangId::from_name("mbt"), @cst.LangId::MoonBit)
  assert_eq(@cst.LangId::from_name("ts"), @cst.LangId::TypeScript)
  assert_eq(@cst.LangId::from_name("py"), @cst.LangId::Python)
  assert_eq(@cst.LangId::from_name("rs"), @cst.LangId::Rust)
  assert_eq(@cst.LangId::from_name("js"), @cst.LangId::JavaScript)
  let custom = @cst.LangId::from_name("cobol")
  assert_eq(custom, @cst.LangId::Custom("cobol"))
  assert_eq(custom.name(), "cobol")
}

///|
/// Coverage for the `LexSpec` constructors and their boolean accessors.
test "coverage: LexSpec accessors" {
  let ts = @cst.LexSpec::typescript()
  assert_true(ts.raw_backtick_strings())
  assert_true(ts.template_strings())
  assert_true(ts.char_literals())
  assert_eq(ts.default_expando(), '$')
  assert_eq(ts.line_comment_prefixes().length(), 1)
  assert_true(ts.block_comments())
  assert_true(ts.moonbit_multiline_strings() == false)

  let mbt = @cst.LexSpec::moonbit()
  assert_true(mbt.char_literals())
  assert_true(mbt.moonbit_multiline_strings())
  assert_true(mbt.nested_block_comments())

  let rust = @cst.LexSpec::rust()
  assert_true(rust.rust_raw_strings())
  assert_true(rust.python_triple_strings() == false)

  let py = @cst.LexSpec::python()
  assert_true(py.hash_line_comments())
  assert_true(py.python_triple_strings())
  assert_eq(py.string_delims().length(), 4)

  let js = @cst.LexSpec::javascript()
  assert_true(js.template_strings())
  let tsx = @cst.LexSpec::tsx()
  assert_true(tsx.template_strings())

  let json = @cst.LexSpec::json()
  assert_eq(json.string_delims().length(), 1)
  assert_true(json.hash_line_comments() == false)

  let plain = @cst.LexSpec::c_like()
  assert_true(plain.raw_backtick_strings() == false)
  assert_true(plain.char_literals())
}

///|
/// Coverage for `ContextWrapper` construction and accessors.
test "coverage: ContextWrapper accessors" {
  let cw = @cst.ContextWrapper::new(
    "fn-body",
    "fn f() { ",
    " }",
    Some("block"),
    [@cst.SelectorStep::ByKind("block"), @cst.SelectorStep::ByField("body")],
  )
  assert_eq(cw.name(), "fn-body")
  assert_eq(cw.prefix(), "fn f() { ")
  assert_eq(cw.suffix(), " }")
  assert_eq(cw.target_kind(), Some("block"))
  assert_eq(cw.selector_path().length(), 2)
}

///|
/// Coverage for the `Show` impl of every `ParseAdapterError` variant.
test "coverage: ParseAdapterError Show for every variant" {
  let errors : Array[@cst.ParseAdapterError] = [
    @cst.ParseAdapterError::ParseFailed(lang=@cst.LangId::Python, detail="eof"),
    @cst.ParseAdapterError::LanguageNotParseable(
      lang=@cst.LangId::Tsx,
      scanner=Some("indent"),
    ),
    @cst.ParseAdapterError::LanguageNotParseable(
      lang=@cst.LangId::Rust,
      scanner=None,
    ),
    @cst.ParseAdapterError::UnsupportedLanguage(lang=@cst.LangId::Custom("x")),
    @cst.ParseAdapterError::InvalidUtf8(detail="byte 1"),
  ]
  let rendered : Array[String] = errors.map(fn(e) { Show::to_string(e) })
  assert_eq(rendered[0], "parse failed for python: eof")
  assert_eq(rendered[1], "language tsx is not parseable (scanner indent)")
  assert_eq(rendered[2], "language rust is not parseable (scanner <none>)")
  assert_eq(rendered[3], "unsupported language: x")
  assert_eq(rendered[4], "invalid UTF-8: byte 1")
}
