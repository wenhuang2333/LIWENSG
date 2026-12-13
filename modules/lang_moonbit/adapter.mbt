///|
/// MoonBit native frontend backed by `moonbitlang/parser@0.4.10`.
pub struct MoonBitFrontend {
  lang : @cst.LangId
}

///|
pub fn MoonBitFrontend::new() -> MoonBitFrontend {
  { lang: @cst.LangId::MoonBit }
}

///|
fn decode_source(source : Bytes) -> String raise @cst.ParseAdapterError {
  let bom = @cst.utf8_bom_len(source[:])
  let view = source[bom:source.length()]
  @utf8.decode(view) catch {
    _ => raise @cst.ParseAdapterError::InvalidUtf8(detail="malformed UTF-8 source")
  }
}

///|
pub fn MoonBitFrontend::parse_source(
  _self : MoonBitFrontend,
  source : Bytes,
) -> @cst.CstTree raise @cst.ParseAdapterError {
  let text = decode_source(source)
  let result = @untyped_cst.parse_structure(text, name="<liwensg>")
  let map = @cst.Utf16ToUtf8Map::from_utf8(source[:])
  lower_parse_root(
    result.root,
    source,
    @cst.LangId::MoonBit,
    map,
    result.diagnostics.length(),
  )
}

///|
pub fn MoonBitFrontend::parse_mbtx(
  _self : MoonBitFrontend,
  source : Bytes,
) -> @cst.CstTree raise @cst.ParseAdapterError {
  let text = decode_source(source)
  let result = @untyped_cst.parse_mbtx(text, name="<liwensg-script>")
  let map = @cst.Utf16ToUtf8Map::from_utf8(source[:])
  lower_parse_root(
    result.body.root,
    source,
    @cst.LangId::MoonBit,
    map,
    result.body.diagnostics.length() + result.diagnostics.length(),
  )
}

///|
fn parse_fragment_impl(
  fragment : Bytes,
  hint : @cst.FragmentHint,
) -> @cst.CstTree? {
  if hint != @cst.FragmentHint::Expr {
    return None
  }
  let text = decode_source(fragment) catch {
    _ => return None
  }
  let result = @untyped_cst.parse_expression(text, name="<liwensg-fragment>")
  let map = @cst.Utf16ToUtf8Map::from_utf8(fragment[:])
  Some(
    lower_parse_root(
      result.root,
      fragment,
      @cst.LangId::MoonBit,
      map,
      result.diagnostics.length(),
    ),
  )
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn lang_id(self) {
  self.lang
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn extensions(_self) {
  [".mbt", ".mbtx"]
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn lex_spec(_self) {
  @cst.LexSpec::moonbit()
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn context_wrappers(
  _self,
) {
  moonbit_context_wrappers()
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn is_trivia_kind(
  _self,
  kind,
) {
  match kind {
    "comment"
    | "doc_comment"
    | "block_separator"
    | "whitespace"
    | "newline" => true
    _ => false
  }
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "expression" || kind == "group_expr"
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn parse(self, source) {
  self.parse_source(source)
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn open_incremental_session(
  _self,
  _initial_source,
) {
  None
}

///|
pub impl @cst.FrontendAdapter for MoonBitFrontend with fn parse_fragment(
  _self,
  fragment,
  hint,
) {
  parse_fragment_impl(fragment, hint)
}
