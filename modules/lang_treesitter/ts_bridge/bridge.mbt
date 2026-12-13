///|
/// Validate a vendored grammar and its external scanner before use.
pub fn verify_ts_language(
  lang : @cst.LangId,
  ts_lang : @treesitter.Language,
) -> @treesitter.Language raise @cst.ParseAdapterError {
  if !ts_lang.is_parseable() {
    raise @cst.ParseAdapterError::LanguageNotParseable(
      lang~,
      scanner=ts_lang.name(),
    )
  }
  ts_lang
}

///|
/// Bind a raw `@language.Language` and attach an external scanner by name.
pub fn bind_raw_ts_language(
  lang : @cst.LangId,
  raw : @language.Language,
  scanner_name : String?,
) -> @treesitter.Language raise @cst.ParseAdapterError {
  let bound = match scanner_name {
    Some(name) =>
      @treesitter.Language::new(
        raw,
        external_scanner?=@scanners.scanner_for(name),
      )
    None => @treesitter.Language::new(raw)
  }
  verify_ts_language(lang, bound)
}

///|
/// Parse a full source with a freshly created parser.
pub fn parse_full(
  lang : @cst.LangId,
  language : @treesitter.Language,
  source : Bytes,
  old_tree? : @treesitter.Tree,
) -> @treesitter.Tree raise @cst.ParseAdapterError {
  let parser = @treesitter.Parser::new()
  parser.set_language(language) catch {
    error =>
      raise @cst.ParseAdapterError::ParseFailed(
        lang~,
        detail="set_language failed: " + Show::to_string(error),
      )
  }
  let parsed = match old_tree {
    Some(old) => parser.parse(source[:], old_tree=old)
    None => parser.parse(source[:])
  }
  guard parsed is Some(tree) else {
    raise @cst.ParseAdapterError::ParseFailed(
      lang~,
      detail="treesitter returned no tree",
    )
  }
  tree
}

///|
/// Pure iterative TreeCursor lowering: O(V) time, zero recursion stack.
pub fn lower_ts_tree(
  source : Bytes,
  lang : @cst.LangId,
  ts_tree : @treesitter.Tree,
  is_trivia : (String) -> Bool,
) -> @cst.CstTree {
  let builder = @cst.CstBuilder::new(source, lang)
  let cursor = ts_tree.root_node().walk()
  let mut visiting = true
  while visiting {
    let node = cursor.node()
    let kind = node.kind()
    let field = cursor.field_name().unwrap_or("")
    let mut flags : UInt32 = 0U
    if node.is_named() {
      flags = flags | @cst.FLAG_NAMED
    }
    if is_trivia(kind) {
      flags = flags | @cst.FLAG_TRIVIA
    }
    if node.is_error() || kind == "ERROR" {
      flags = flags | @cst.FLAG_ERROR
    }
    if node.is_missing() {
      flags = flags | @cst.FLAG_MISSING
    }
    if node.child_count() == 0 {
      flags = flags | @cst.FLAG_LEAF
    }
    builder.open_node(kind, field, node.start_byte(), node.end_byte(), flags)
    if cursor.goto_first_child() {
      continue
    }
    builder.close_node()
    let mut advanced = false
    while !advanced {
      if cursor.goto_next_sibling() {
        advanced = true
      } else if cursor.goto_parent() {
        builder.close_node()
      } else {
        visiting = false
        advanced = true
      }
    }
  }
  builder.finish()
}

///|
/// Full parse + lowering for a Tree-sitter language.
pub fn parse_with_language(
  lang : @cst.LangId,
  language : @treesitter.Language,
  source : Bytes,
  is_trivia : (String) -> Bool,
) -> @cst.CstTree raise @cst.ParseAdapterError {
  let tree = parse_full(lang, language, source)
  lower_ts_tree(source, lang, tree, is_trivia)
}

///|
/// Open an incremental session for a Tree-sitter language.
pub fn open_session_with_language(
  lang : @cst.LangId,
  language : @treesitter.Language,
  source : Bytes,
  is_trivia : (String) -> Bool,
) -> TsIncrementalSession raise @cst.ParseAdapterError {
  TsIncrementalSession::new(lang, language, is_trivia, source)
}
