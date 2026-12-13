///|
/// JavaScript fallback frontend (vendored `tree-sitter-javascript`).
pub struct JavaScriptFrontend {
  language : @treesitter.Language
}

///|
pub fn JavaScriptFrontend::new() -> JavaScriptFrontend raise @cst.ParseAdapterError {
  let language = @ts_bridge.verify_ts_language(
    @cst.LangId::JavaScript,
    @javascript.language(),
  )
  { language, }
}

///|
fn js_is_trivia(kind : String) -> Bool {
  match kind {
    "comment" | "html_comment" | "hash_bang_line" => true
    _ => false
  }
}

///|
fn js_wrappers() -> Array[@cst.ContextWrapper] {
  [
    @cst.ContextWrapper::new("js_top", "", "", Some("program"), []),
    @cst.ContextWrapper::new(
      "js_expr",
      "(",
      ")",
      Some("expression_statement"),
      [
        @cst.SelectorStep::ByKind("parenthesized_expression"),
        @cst.SelectorStep::ByNamedIndex(0),
      ],
    ),
    @cst.ContextWrapper::new(
      "js_object_member",
      "const __sg__ = { ",
      " }",
      Some("object"),
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
  ]
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn lang_id(_self) {
  @cst.LangId::JavaScript
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn extensions(_self) {
  [".js", ".mjs", ".cjs", ".jsx"]
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn lex_spec(_self) {
  @cst.LexSpec::javascript()
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn context_wrappers(
  _self,
) {
  js_wrappers()
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn is_trivia_kind(
  _self,
  kind,
) {
  js_is_trivia(kind)
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "expression_statement" || kind == "program"
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn parse(self, source) {
  @ts_bridge.parse_with_language(
    @cst.LangId::JavaScript,
    self.language,
    source,
    js_is_trivia,
  )
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn open_incremental_session(
  self,
  source,
) {
  Some(
    @ts_bridge.open_session_with_language(
      @cst.LangId::JavaScript,
      self.language,
      source,
      js_is_trivia,
    ),
  )
}

///|
pub impl @cst.FrontendAdapter for JavaScriptFrontend with fn parse_fragment(
  _self,
  _fragment,
  _hint,
) {
  None
}

///|
/// JSON fallback frontend (vendored `tree-sitter-json`, no external scanner).
pub struct JsonFrontend {
  language : @treesitter.Language
}

///|
pub fn JsonFrontend::new() -> JsonFrontend raise @cst.ParseAdapterError {
  let language = @ts_bridge.verify_ts_language(
    @cst.LangId::Json,
    @json.language(),
  )
  { language, }
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn lang_id(_self) {
  @cst.LangId::Json
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn extensions(_self) {
  [".json", ".jsonc"]
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn lex_spec(_self) {
  @cst.LexSpec::json()
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn context_wrappers(_self) {
  [@cst.ContextWrapper::new("json_value", "", "", Some("document"), [])]
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn is_trivia_kind(
  _self,
  kind,
) {
  kind == "comment"
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "document"
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn parse(self, source) {
  @ts_bridge.parse_with_language(@cst.LangId::Json, self.language, source, fn(
    kind,
  ) {
    kind == "comment"
  })
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn open_incremental_session(
  self,
  source,
) {
  Some(
    @ts_bridge.open_session_with_language(
      @cst.LangId::Json,
      self.language,
      source,
      fn(kind) { kind == "comment" },
    ),
  )
}

///|
pub impl @cst.FrontendAdapter for JsonFrontend with fn parse_fragment(
  _self,
  _fragment,
  _hint,
) {
  None
}
