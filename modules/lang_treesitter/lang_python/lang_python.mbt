///|
/// Python frontend backed by the vendored `tree-sitter-python` grammar and its
/// INDENT / DEDENT external scanner.
pub struct PythonFrontend {
  language : @treesitter.Language
}

///|
pub fn PythonFrontend::new() -> PythonFrontend raise @cst.ParseAdapterError {
  let language = @ts_bridge.verify_ts_language(
    @cst.LangId::Python,
    @python.language(),
  )
  { language, }
}

///|
fn py_is_trivia(kind : String) -> Bool {
  match kind {
    "comment" | "line_continuation" => true
    _ => false
  }
}

///|
fn wrapper(
  name : String,
  prefix : String,
  suffix : String,
  target_kind : String,
  selector_path : Array[@cst.SelectorStep],
) -> @cst.ContextWrapper {
  @cst.ContextWrapper::new(name, prefix, suffix, Some(target_kind), selector_path)
}

///|
fn py_context_wrappers() -> Array[@cst.ContextWrapper] {
  [
    wrapper("py_top", "", "", "module", []),
    wrapper(
      "py_block",
      "async def __sg_ctx__():\n    ",
      "",
      "block",
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
    wrapper(
      "py_class_member",
      "class __sg_cls__:\n    ",
      "",
      "block",
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
    wrapper(
      "py_expr",
      "__sg_v__ = (",
      ")",
      "assignment",
      [
        @cst.SelectorStep::ByField("right"),
        @cst.SelectorStep::ByKind("parenthesized_expression"),
        @cst.SelectorStep::ByNamedIndex(0),
      ],
    ),
    wrapper(
      "py_params",
      "def __sg_ctx__(",
      "): pass",
      "parameters",
      [],
    ),
  ]
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn lang_id(_self) {
  @cst.LangId::Python
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn extensions(_self) {
  [".py", ".pyi"]
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn lex_spec(_self) {
  @cst.LexSpec::python()
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn context_wrappers(_self) {
  py_context_wrappers()
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn is_trivia_kind(
  _self,
  kind,
) {
  py_is_trivia(kind)
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "expression_statement" || kind == "module"
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn parse(self, source) {
  @ts_bridge.parse_with_language(
    @cst.LangId::Python,
    self.language,
    source,
    py_is_trivia,
  )
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn open_incremental_session(
  self,
  source,
) {
  Some(
    @ts_bridge.open_session_with_language(
      @cst.LangId::Python,
      self.language,
      source,
      py_is_trivia,
    ),
  )
}

///|
pub impl @cst.FrontendAdapter for PythonFrontend with fn parse_fragment(
  _self,
  _fragment,
  _hint,
) {
  None
}
