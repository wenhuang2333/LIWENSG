///|
/// Language identity across both frontends.
#derive(Eq, Compare, Hash, @debug.Debug)
pub(all) enum LangId {
  MoonBit
  TypeScript
  Tsx
  Python
  Rust
  JavaScript
  Json
  Custom(String)
}

///|
pub fn LangId::name(self : LangId) -> String {
  match self {
    MoonBit => "moonbit"
    TypeScript => "typescript"
    Tsx => "tsx"
    Python => "python"
    Rust => "rust"
    JavaScript => "javascript"
    Json => "json"
    Custom(name) => name
  }
}

///|
pub fn LangId::from_name(name : String) -> LangId {
  match name {
    "moonbit" | "mbt" => MoonBit
    "typescript" | "ts" => TypeScript
    "tsx" => Tsx
    "python" | "py" => Python
    "rust" | "rs" => Rust
    "javascript" | "js" => JavaScript
    "json" => Json
    other => Custom(other)
  }
}

///|
/// One string literal delimiter recognised by the lexer-aware escaper.
#derive(Eq, @debug.Debug)
pub(all) enum StringDelim {
  SingleQuote
  DoubleQuote
  Backtick
  TripleSingle
  TripleDouble
  RawHashes(Int32)
}

///|
/// Lexical facts a pattern escaper needs to avoid corrupting metavariables.
pub struct LexSpec {
  default_expando : Char
  line_comment_prefixes : Array[String]
  mut hash_line_comments : Bool
  mut block_comments : Bool
  mut nested_block_comments : Bool
  string_delims : Array[StringDelim]
  mut raw_backtick_strings : Bool
  mut template_strings : Bool
  mut char_literals : Bool
  mut rust_raw_strings : Bool
  mut python_triple_strings : Bool
  mut moonbit_multiline_strings : Bool
}

///|
pub fn LexSpec::default_expando(self : LexSpec) -> Char {
  self.default_expando
}

///|
pub fn LexSpec::line_comment_prefixes(self : LexSpec) -> Array[String] {
  self.line_comment_prefixes
}

///|
pub fn LexSpec::hash_line_comments(self : LexSpec) -> Bool {
  self.hash_line_comments
}

///|
pub fn LexSpec::block_comments(self : LexSpec) -> Bool {
  self.block_comments
}

///|
pub fn LexSpec::nested_block_comments(self : LexSpec) -> Bool {
  self.nested_block_comments
}

///|
pub fn LexSpec::string_delims(self : LexSpec) -> Array[StringDelim] {
  self.string_delims
}

///|
pub fn LexSpec::raw_backtick_strings(self : LexSpec) -> Bool {
  self.raw_backtick_strings
}

///|
pub fn LexSpec::template_strings(self : LexSpec) -> Bool {
  self.template_strings
}

///|
pub fn LexSpec::char_literals(self : LexSpec) -> Bool {
  self.char_literals
}

///|
pub fn LexSpec::rust_raw_strings(self : LexSpec) -> Bool {
  self.rust_raw_strings
}

///|
pub fn LexSpec::python_triple_strings(self : LexSpec) -> Bool {
  self.python_triple_strings
}

///|
pub fn LexSpec::moonbit_multiline_strings(self : LexSpec) -> Bool {
  self.moonbit_multiline_strings
}

///|
fn lex_spec_base() -> LexSpec {
  {
    default_expando: '$',
    line_comment_prefixes: Array(),
    hash_line_comments: false,
    block_comments: false,
    nested_block_comments: false,
    string_delims: Array(),
    raw_backtick_strings: false,
    template_strings: false,
    char_literals: false,
    rust_raw_strings: false,
    python_triple_strings: false,
    moonbit_multiline_strings: false,
  }
}

///|
pub fn LexSpec::moonbit() -> LexSpec {
  let spec = lex_spec_base()
  spec.line_comment_prefixes.push("//")
  spec.block_comments = true
  spec.nested_block_comments = true
  spec.string_delims.push(StringDelim::DoubleQuote)
  spec.char_literals = true
  spec.moonbit_multiline_strings = true
  spec
}

///|
pub fn LexSpec::c_like(raw_backtick_strings? : Bool = false) -> LexSpec {
  let spec = lex_spec_base()
  spec.line_comment_prefixes.push("//")
  spec.block_comments = true
  spec.string_delims.push(StringDelim::SingleQuote)
  spec.string_delims.push(StringDelim::DoubleQuote)
  if raw_backtick_strings {
    spec.string_delims.push(StringDelim::Backtick)
    spec.raw_backtick_strings = true
  }
  spec.char_literals = true
  spec
}

///|
pub fn LexSpec::typescript() -> LexSpec {
  let spec = LexSpec::c_like(raw_backtick_strings=true)
  spec.template_strings = true
  spec
}

///|
pub fn LexSpec::tsx() -> LexSpec {
  LexSpec::typescript()
}

///|
pub fn LexSpec::javascript() -> LexSpec {
  LexSpec::typescript()
}

///|
pub fn LexSpec::python() -> LexSpec {
  let spec = lex_spec_base()
  spec.hash_line_comments = true
  spec.string_delims.push(StringDelim::SingleQuote)
  spec.string_delims.push(StringDelim::DoubleQuote)
  spec.string_delims.push(StringDelim::TripleSingle)
  spec.string_delims.push(StringDelim::TripleDouble)
  spec.python_triple_strings = true
  spec
}

///|
pub fn LexSpec::rust() -> LexSpec {
  let spec = lex_spec_base()
  spec.line_comment_prefixes.push("//")
  spec.block_comments = true
  spec.nested_block_comments = true
  spec.string_delims.push(StringDelim::SingleQuote)
  spec.string_delims.push(StringDelim::DoubleQuote)
  spec.char_literals = true
  spec.rust_raw_strings = true
  spec
}

///|
pub fn LexSpec::json() -> LexSpec {
  let spec = lex_spec_base()
  spec.string_delims.push(StringDelim::DoubleQuote)
  spec
}

///|
/// How to interpret a pattern fragment when the frontend offers a shortcut
/// parser (e.g. `@untyped_cst.parse_expression`).
#derive(Eq, @debug.Debug)
pub(all) enum FragmentHint {
  Expr
  Statement
  Type
  Pattern
  Attribute
  Args
  Params
}

///|
/// One step of a selector path used to extract the target subtree after
/// context wrapping.
#derive(Eq, @debug.Debug)
pub(all) enum SelectorStep {
  ByKind(String)
  ByField(String)
  ByNamedIndex(Int32)
}

///|
/// A syntactic context wrapper tried by the pattern compiler when a bare
/// fragment does not parse cleanly.
pub struct ContextWrapper {
  name : String
  prefix : String
  suffix : String
  target_kind : String?
  selector_path : Array[SelectorStep]
}

///|
pub fn ContextWrapper::new(
  name : String,
  prefix : String,
  suffix : String,
  target_kind : String?,
  selector_path : Array[SelectorStep],
) -> ContextWrapper {
  { name, prefix, suffix, target_kind, selector_path }
}

///|
pub fn ContextWrapper::name(self : ContextWrapper) -> String {
  self.name
}

///|
pub fn ContextWrapper::prefix(self : ContextWrapper) -> String {
  self.prefix
}

///|
pub fn ContextWrapper::suffix(self : ContextWrapper) -> String {
  self.suffix
}

///|
pub fn ContextWrapper::target_kind(self : ContextWrapper) -> String? {
  self.target_kind
}

///|
pub fn ContextWrapper::selector_path(self : ContextWrapper) -> Array[SelectorStep] {
  self.selector_path
}

///|
/// An ordered byte edit against the old source, expressed in the old byte
/// coordinate system. `replacement` is used to advance Point rows/columns.
#valtype
pub struct EditDelta {
  start_byte : Int32
  old_end_byte : Int32
  new_end_byte : Int32
  replacement : BytesView
}

///|
pub fn EditDelta::new(
  start_byte : Int32,
  old_end_byte : Int32,
  new_end_byte : Int32,
  replacement : BytesView,
) -> EditDelta {
  { start_byte, old_end_byte, new_end_byte, replacement }
}

///|
pub fn EditDelta::start_byte(self : EditDelta) -> Int32 {
  self.start_byte
}

///|
pub fn EditDelta::old_end_byte(self : EditDelta) -> Int32 {
  self.old_end_byte
}

///|
pub fn EditDelta::new_end_byte(self : EditDelta) -> Int32 {
  self.new_end_byte
}

///|
pub fn EditDelta::replacement(self : EditDelta) -> BytesView {
  self.replacement
}

///|
/// Result of an incremental reparse.
pub(all) struct IncrementalParseResult {
  tree : CstTree
  changed_ranges : Array[ByteSpan]
  used_incremental : Bool
}

///|
pub fn IncrementalParseResult::tree(self : IncrementalParseResult) -> CstTree {
  self.tree
}

///|
pub fn IncrementalParseResult::changed_ranges(
  self : IncrementalParseResult,
) -> Array[ByteSpan] {
  self.changed_ranges
}

///|
pub fn IncrementalParseResult::used_incremental(
  self : IncrementalParseResult,
) -> Bool {
  self.used_incremental
}

///|
/// Frontend failure modes.
#derive(@debug.Debug)
pub(all) suberror ParseAdapterError {
  ParseFailed(lang~ : LangId, detail~ : String)
  LanguageNotParseable(lang~ : LangId, scanner~ : String?)
  UnsupportedLanguage(lang~ : LangId)
  InvalidUtf8(detail~ : String)
}

///|
pub impl Show for ParseAdapterError with fn output(self, logger) {
  let text = match self {
    ParseFailed(lang~, detail~) =>
      "parse failed for " + lang.name() + ": " + detail
    LanguageNotParseable(lang~, scanner~) =>
      "language " +
      lang.name() +
      " is not parseable (scanner " +
      scanner.unwrap_or("<none>") +
      ")"
    UnsupportedLanguage(lang~) => "unsupported language: " + lang.name()
    InvalidUtf8(detail~) => "invalid UTF-8: " + detail
  }
  logger.write_string(text)
}

///|
/// Optional incremental reparse session. Tree-sitter frontends implement this;
/// the MoonBit frontend returns `None` and callers fall back to full parses.
pub(open) trait IncrementalSession {
  fn current_tree(Self) -> CstTree
  fn apply_edits_and_reparse(
    Self,
    ArrayView[EditDelta],
    Bytes,
  ) -> IncrementalParseResult raise ParseAdapterError
}

///|
/// The only cross-module boundary of the frontend layer. Called at parse and
/// pattern-compile time, never from the matching hot path.
pub(open) trait FrontendAdapter {
  fn lang_id(Self) -> LangId
  fn extensions(Self) -> Array[String]
  fn lex_spec(Self) -> LexSpec
  fn context_wrappers(Self) -> Array[ContextWrapper]
  fn is_trivia_kind(Self, String) -> Bool
  fn is_unwrap_shell_kind(Self, String) -> Bool
  fn parse(Self, Bytes) -> CstTree raise ParseAdapterError
  fn open_incremental_session(Self, Bytes) -> (&IncrementalSession)? raise ParseAdapterError
  fn parse_fragment(Self, Bytes, FragmentHint) -> CstTree?
}
