///|
/// Rust frontend backed by the vendored `tree-sitter-rust` grammar (raw
/// strings, nested block comments and the Rust external scanner).
pub struct RustFrontend {
  language : @treesitter.Language
}

///|
pub fn RustFrontend::new() -> RustFrontend raise @cst.ParseAdapterError {
  let language = @ts_bridge.verify_ts_language(
    @cst.LangId::Rust,
    @rust.language(),
  )
  { language, }
}

///|
fn rust_is_trivia(kind : String) -> Bool {
  match kind {
    "line_comment" | "block_comment" => true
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
fn rust_context_wrappers() -> Array[@cst.ContextWrapper] {
  [
    wrapper("rs_top", "", "", "source_file", []),
    wrapper(
      "rs_block",
      "async fn __sg_ctx__() { ",
      " }",
      "block",
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
    wrapper(
      "rs_match_arm",
      "fn __sg_ctx__() { match __sg_x__ { ",
      " } }",
      "match_block",
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
    wrapper(
      "rs_impl_item",
      "impl __sg_T__ { ",
      " }",
      "declaration_list",
      [@cst.SelectorStep::ByNamedIndex(0)],
    ),
    wrapper(
      "rs_type",
      "type __sg_T__ = ",
      ";",
      "type_item",
      [@cst.SelectorStep::ByField("type")],
    ),
    wrapper(
      "rs_pattern",
      "fn __sg_ctx__() { let ",
      " = __sg_x__; }",
      "let_declaration",
      [@cst.SelectorStep::ByField("pattern")],
    ),
  ]
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn lang_id(_self) {
  @cst.LangId::Rust
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn extensions(_self) {
  [".rs"]
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn lex_spec(_self) {
  @cst.LexSpec::rust()
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn context_wrappers(_self) {
  rust_context_wrappers()
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn is_trivia_kind(
  _self,
  kind,
) {
  rust_is_trivia(kind)
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "expression_statement" || kind == "source_file"
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn parse(self, source) {
  @ts_bridge.parse_with_language(
    @cst.LangId::Rust,
    self.language,
    source,
    rust_is_trivia,
  )
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn open_incremental_session(
  self,
  source,
) {
  Some(
    @ts_bridge.open_session_with_language(
      @cst.LangId::Rust,
      self.language,
      source,
      rust_is_trivia,
    ),
  )
}

///|
pub impl @cst.FrontendAdapter for RustFrontend with fn parse_fragment(
  _self,
  _fragment,
  _hint,
) {
  None
}
