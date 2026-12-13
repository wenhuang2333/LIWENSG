///|
/// Minimal S-expression frontend used to exercise the matcher without pulling
/// third-party grammars into `core`.
struct MockFrontend {
  dummy : Unit
}

///|
fn MockFrontend::new() -> MockFrontend {
  { dummy: (), }
}

///|
priv struct MockCursor {
  chars : Array[Char]
  mut i : Int32
}

///|
fn mock_skip_ws(cur : MockCursor) -> Unit {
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
fn mock_read_token(cur : MockCursor) -> String {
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
fn mock_find_close(chars : Array[Char], open_index : Int32) -> Int32 {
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
fn mock_flags(kind : String) -> UInt32 {
  if kind == "comment" {
    return @cst.FLAG_TRIVIA
  }
  if kind.has_prefix("_") {
    return 0U
  }
  @cst.FLAG_NAMED
}

///|
fn mock_parse_node(b : @cst.CstBuilder, cur : MockCursor) -> Unit {
  mock_skip_ws(cur)
  if cur.i >= cur.chars.length() || cur.chars[cur.i] == ')' {
    return
  }
  let start = cur.i
  if cur.chars[cur.i] != '(' {
    let token = mock_read_token(cur)
    let flags = if token.has_prefix("_") && !token.has_prefix("__") {
      0U
    } else {
      @cst.FLAG_NAMED
    }
    b.open_node("atom", "", start, cur.i, flags)
    b.close_node()
    return
  }
  cur.i = cur.i + 1
  mock_skip_ws(cur)
  let token = mock_read_token(cur)
  let colon = token.find(":")
  let (kind, field) = match colon {
    Some(pos) => (token[:pos].to_owned(), token[pos + 1:].to_owned())
    None => (token, "")
  }
  let end = mock_find_close(cur.chars, start) + 1
  b.open_node(kind, field, start, end, mock_flags(kind))
  while true {
    mock_skip_ws(cur)
    if cur.i >= cur.chars.length() || cur.chars[cur.i] == ')' {
      break
    }
    mock_parse_node(b, cur)
  }
  if cur.i < cur.chars.length() && cur.chars[cur.i] == ')' {
    cur.i = cur.i + 1
  }
  b.close_node()
}

///|
fn mock_parse(text : String) -> @cst.CstTree {
  let chars = text.to_array()
  let bytes = @utf8.encode(text)
  let b = @cst.CstBuilder::new(bytes, @cst.LangId::Custom("mock"))
  b.open_node("program", "", 0, chars.length(), @cst.FLAG_NAMED)
  let cur : MockCursor = { chars, i: 0, }
  while true {
    mock_skip_ws(cur)
    if cur.i >= chars.length() {
      break
    }
    mock_parse_node(b, cur)
  }
  b.close_node()
  b.finish()
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn lang_id(self) {
  let _ = self.dummy
  @cst.LangId::Custom("mock")
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn extensions(_self) {
  [".mock"]
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn lex_spec(_self) {
  @cst.LexSpec::c_like()
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn context_wrappers(_self) {
  []
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn is_trivia_kind(_self, kind) {
  kind == "comment"
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn is_unwrap_shell_kind(
  _self,
  kind,
) {
  kind == "program"
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn parse(_self, source) {
  mock_parse(@utf8.decode_lossy(source))
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn open_incremental_session(
  _self,
  _source,
) {
  None
}

///|
impl @cst.FrontendAdapter for MockFrontend with fn parse_fragment(
  _self,
  fragment,
  _hint,
) {
  Some(mock_parse(@utf8.decode_lossy(fragment)))
}

///|
fn mock_tree(text : String) -> @cst.CstTree {
  mock_parse(text)
}

///|
fn compile_mock(rule : @rule.RuleNode) -> CompiledRule {
  let cfg = @rule.RuleConfig::new("test", @cst.LangId::Custom("mock"), rule)
  compile_rule(MockFrontend::new(), cfg) catch {
    e => abort("compile failed: " + Show::to_string(e))
  }
}

///|
fn match_nodes(tree : @cst.CstTree, rule : CompiledRule) -> Array[Int32] {
  let matches = match_all_rules(tree, [rule])
  let out : Array[Int32] = Array()
  for m in matches {
    out.push(m.node)
  }
  out.sort()
  out
}
