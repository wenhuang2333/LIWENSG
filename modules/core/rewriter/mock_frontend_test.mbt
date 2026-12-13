///|
/// Minimal S-expression frontend for rewriter tests. `core` must stay free of
/// third-party grammars, so the tests parse a toy language directly. Any token
/// starting with `!` is marked as a syntax ERROR node, which lets Tier 1 tests
/// inject bad edits deterministically.
struct RwMock {
  dummy : Unit
}

///|
fn RwMock::new() -> RwMock {
  { dummy: (), }
}

///|
priv struct RwCursor {
  chars : Array[Char]
  mut i : Int32
}

///|
fn rw_skip_ws(cur : RwCursor) -> Unit {
  while cur.i < cur.chars.length() &&
        (
          cur.chars[cur.i] == ' ' ||
          cur.chars[cur.i] == '\n' ||
          cur.chars[cur.i] == '\t' ||
          cur.chars[cur.i] == '\r'
        ) {
    cur.i = cur.i + 1
  }
}

///|
fn rw_read_token(cur : RwCursor) -> String {
  let start = cur.i
  while cur.i < cur.chars.length() &&
        cur.chars[cur.i] != ' ' &&
        cur.chars[cur.i] != '\n' &&
        cur.chars[cur.i] != '\t' &&
        cur.chars[cur.i] != '\r' &&
        cur.chars[cur.i] != '(' &&
        cur.chars[cur.i] != ')' {
    cur.i = cur.i + 1
  }
  String::from_array(cur.chars[start:cur.i])
}

///|
fn rw_find_close(chars : Array[Char], open_index : Int32) -> Int32 {
  let mut depth = 0
  let mut i = open_index
  while i < chars.length() {
    if chars[i] == '(' {
      depth = depth + 1
    } else if chars[i] == ')' {
      depth = depth - 1
      if depth == 0 {
        return i
      }
    }
    i = i + 1
  }
  chars.length() - 1
}

///|
fn rw_kind_flags(kind : String) -> UInt32 {
  if kind == "comment" {
    @cst.FLAG_TRIVIA
  } else if kind.has_prefix("!") {
    @cst.FLAG_NAMED | @cst.FLAG_ERROR
  } else if kind.has_prefix("_") {
    0U
  } else {
    @cst.FLAG_NAMED
  }
}

///|
fn rw_parse_node(b : @cst.CstBuilder, cur : RwCursor) -> Unit {
  rw_skip_ws(cur)
  if cur.i >= cur.chars.length() || cur.chars[cur.i] == ')' {
    return
  }
  let start = cur.i
  if cur.chars[cur.i] != '(' {
    let token = rw_read_token(cur)
    if token.has_prefix("!") {
      b.open_node("ERROR", "", start, cur.i, @cst.FLAG_NAMED | @cst.FLAG_ERROR)
    } else {
      let flags = if token.has_prefix("_") && !token.has_prefix("__") {
        0U
      } else {
        @cst.FLAG_NAMED
      }
      b.open_node("atom", "", start, cur.i, flags)
    }
    b.close_node()
    return
  }
  cur.i = cur.i + 1
  rw_skip_ws(cur)
  let token = rw_read_token(cur)
  let colon = token.find(":")
  let (kind, field) = match colon {
    Some(pos) => (token[:pos].to_owned(), token[pos + 1:].to_owned())
    None => (token, "")
  }
  let end = rw_find_close(cur.chars, start) + 1
  b.open_node(kind, field, start, end, rw_kind_flags(kind))
  while true {
    rw_skip_ws(cur)
    if cur.i >= cur.chars.length() || cur.chars[cur.i] == ')' {
      break
    }
    rw_parse_node(b, cur)
  }
  if cur.i < cur.chars.length() && cur.chars[cur.i] == ')' {
    cur.i = cur.i + 1
  }
  b.close_node()
}

///|
fn rw_parse(text : String) -> @cst.CstTree {
  let chars = text.to_array()
  let bytes = @utf8.encode(text)
  let b = @cst.CstBuilder::new(bytes, @cst.LangId::Custom("rwmock"))
  b.open_node("program", "", 0, chars.length(), @cst.FLAG_NAMED)
  let cur : RwCursor = { chars, i: 0, }
  while true {
    rw_skip_ws(cur)
    if cur.i >= chars.length() {
      break
    }
    rw_parse_node(b, cur)
  }
  b.close_node()
  b.finish()
}

///|
impl @cst.FrontendAdapter for RwMock with fn lang_id(self) {
  let _ = self.dummy
  @cst.LangId::Custom("rwmock")
}

///|
impl @cst.FrontendAdapter for RwMock with fn extensions(_self) {
  [".rwm"]
}

///|
impl @cst.FrontendAdapter for RwMock with fn lex_spec(_self) {
  @cst.LexSpec::c_like()
}

///|
impl @cst.FrontendAdapter for RwMock with fn context_wrappers(_self) {
  []
}

///|
impl @cst.FrontendAdapter for RwMock with fn is_trivia_kind(_self, kind) {
  kind == "comment"
}

///|
impl @cst.FrontendAdapter for RwMock with fn is_unwrap_shell_kind(_self, kind) {
  kind == "program"
}

///|
impl @cst.FrontendAdapter for RwMock with fn parse(_self, source) {
  rw_parse(@utf8.decode_lossy(source))
}

///|
impl @cst.FrontendAdapter for RwMock with fn open_incremental_session(
  _self,
  _source,
) {
  None
}

///|
impl @cst.FrontendAdapter for RwMock with fn parse_fragment(
  _self,
  fragment,
  _hint,
) {
  Some(rw_parse(@utf8.decode_lossy(fragment)))
}

///|
test "mock frontend flags bang tokens as syntax errors" {
  assert_eq(rw_parse("(a x)").error_count(), 0)
  assert_eq(rw_parse("(!bad x)").error_count(), 1)
  assert_eq(rw_parse("(!bad)").error_count(), 1)
}

///|
fn rw_compile(
  id : String,
  node : @rule.RuleNode,
  fix : String?,
) -> @matcher.CompiledRule {
  let base = @rule.RuleConfig::new(id, @cst.LangId::Custom("rwmock"), node)
  let cfg = { ..base, fix, }
  @matcher.compile_rule(RwMock::new(), cfg) catch {
    e => abort("compile failed: " + Show::to_string(e))
  }
}

///|
fn rw_patch(
  rule_id : String,
  start : Int32,
  end : Int32,
  replacement : String,
) -> @rewriter.TextPatch {
  {
    rule_id,
    span: @cst.ByteSpan::new(start, end),
    replacement: @utf8.encode(replacement),
    node_id: 0,
    node_hash: 0UL,
    context_hash: 0UL,
  }
}
