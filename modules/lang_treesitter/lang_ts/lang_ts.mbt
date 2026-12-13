///|
/// TypeScript frontend backed by the vendored `tree-sitter-typescript` grammar.
pub struct TypeScriptFrontend {
  language : @treesitter.Language
}

///|
pub fn TypeScriptFrontend::new() -> TypeScriptFrontend raise @cst.ParseAdapterError {
  let language = @ts_bridge.verify_ts_language(
    @cst.LangId::TypeScript,
    @typescript.language_typescript(),
  )
  { language, }
}

///|
fn ts_is_trivia(kind : String) -> Bool {
  match kind {
    "comment" | "html_comment" | "hash_bang_line" => true
    _ => false
  }
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn lang_id(_self) {
  @cst.LangId::TypeScript
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn extensions(_self) {
  [".ts", ".mts", ".cts"]
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn lex_spec(_self) {
  @cst.LexSpec::typescript()
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn context_wrappers(
  _self,
) {
  ts_context_wrappers(false)
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn is_trivia_kind(
  _self,
  kind,
) {
  ts_is_trivia(kind)
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "expression_statement" || kind == "program"
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn parse(self, source) {
  @ts_bridge.parse_with_language(
    @cst.LangId::TypeScript,
    self.language,
    source,
    ts_is_trivia,
  )
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn open_incremental_session(
  self,
  source,
) {
  Some(
    @ts_bridge.open_session_with_language(
      @cst.LangId::TypeScript,
      self.language,
      source,
      ts_is_trivia,
    ),
  )
}

///|
pub impl @cst.FrontendAdapter for TypeScriptFrontend with fn parse_fragment(
  _self,
  _fragment,
  _hint,
) {
  None
}

///|
/// TSX frontend backed by the same grammar package (`language_tsx`).
pub struct TsxFrontend {
  language : @treesitter.Language
}

///|
pub fn TsxFrontend::new() -> TsxFrontend raise @cst.ParseAdapterError {
  let language = @ts_bridge.verify_ts_language(
    @cst.LangId::Tsx,
    @typescript.language_tsx(),
  )
  { language, }
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn lang_id(_self) {
  @cst.LangId::Tsx
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn extensions(_self) {
  [".tsx"]
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn lex_spec(_self) {
  @cst.LexSpec::tsx()
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn context_wrappers(_self) {
  ts_context_wrappers(true)
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn is_trivia_kind(_self, kind) {
  ts_is_trivia(kind)
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "expression_statement" || kind == "program"
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn parse(self, source) {
  @ts_bridge.parse_with_language(
    @cst.LangId::Tsx,
    self.language,
    source,
    ts_is_trivia,
  )
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn open_incremental_session(
  self,
  source,
) {
  Some(
    @ts_bridge.open_session_with_language(
      @cst.LangId::Tsx,
      self.language,
      source,
      ts_is_trivia,
    ),
  )
}

///|
pub impl @cst.FrontendAdapter for TsxFrontend with fn parse_fragment(
  _self,
  _fragment,
  _hint,
) {
  None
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
fn ts_context_wrappers(tsx : Bool) -> Array[@cst.ContextWrapper] {
  let base : Array[@cst.ContextWrapper] = [
    wrapper("ts_top", "", "", "program", []),
    wrapper(
      "ts_expr",
      "(",
      ")",
      "expression_statement",
      [
        @cst.SelectorStep::ByKind("parenthesized_expression"),
        @cst.SelectorStep::ByNamedIndex(0),
      ],
    ),
    wrapper(
      "ts_object_member",
      "const __sg__ = { ",
      " }",
      "object",
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
    wrapper(
      "ts_class_member",
      "class __sg__ { ",
      " }",
      "class_body",
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
    wrapper(
      "ts_type",
      "type __sg__ = ",
      "",
      "type_alias_declaration",
      [@cst.SelectorStep::ByKind("type_identifier")],
    ),
  ]
  if tsx {
    base.push(
      wrapper(
        "tsx_attribute",
        "const __sg__ = <__sg_el ",
        " />",
        "jsx_self_closing_element",
        [@cst.SelectorStep::ByNamedIndex(0)],
      ),
    )
  }
  base
}
