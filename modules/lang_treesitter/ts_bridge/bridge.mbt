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
/// Look up a cached `symbol id -> value` entry, or `-1` when absent.
fn cache_lookup(cache : Array[Int32], key : Int32) -> Int32 {
  if key >= 0 && key < cache.length() {
    cache[key]
  } else {
    -1
  }
}

///|
/// Store a `symbol id -> value` entry, growing the dense cache as needed.
fn cache_store(cache : Array[Int32], key : Int32, value : Int32) -> Unit {
  while cache.length() <= key {
    cache.push(-1)
  }
  if key >= 0 {
    cache[key] = value
  }
}

///|
/// Pure iterative TreeCursor lowering: O(V) time, zero recursion stack.
///
/// Symbol ids and field ids are cached densely, so only the *first* occurrence
/// of each kind/field performs a string hash-map interning; every later node
/// uses the numeric id directly. Assignment order is identical to interning by
/// name on first encounter, so ids are byte-for-byte reproducible.
pub fn lower_ts_tree(
  source : Bytes,
  lang : @cst.LangId,
  ts_tree : @treesitter.Tree,
  is_trivia : (String) -> Bool,
) -> @cst.CstTree {
  let builder = @cst.CstBuilder::new(source, lang)
  builder.reserve_nodes(ts_tree.root_node().descendant_count())
  let cursor = ts_tree.root_node().walk()
  // Dense caches: tree-sitter symbol id -> (CST kind id, extra name flags).
  let kind_ids : Array[Int32] = Array()
  let kind_flags : Array[Int32] = Array()
  let field_ids : Array[Int32] = Array()
  let mut visiting = true
  while visiting {
    let node = cursor.node()
    let sym = node.kind_id()
    let mut kind_id = cache_lookup(kind_ids, sym)
    let mut kind_bits : UInt32 = 0U
    if kind_id < 0 {
      let kind = node.kind()
      kind_id = builder.intern_kind(kind)
      if is_trivia(kind) {
        kind_bits = kind_bits | @cst.FLAG_TRIVIA
      }
      if kind == "ERROR" {
        kind_bits = kind_bits | @cst.FLAG_ERROR
      }
      cache_store(kind_ids, sym, kind_id)
      cache_store(kind_flags, sym, kind_bits.reinterpret_as_int())
    } else {
      let cached = cache_lookup(kind_flags, sym)
      kind_bits = if cached < 0 { 0U } else { cached.reinterpret_as_uint() }
    }
    let ts_field = cursor.field_id()
    let field_id = match ts_field {
      None => 0
      Some(fid) => {
        let cached = cache_lookup(field_ids, fid)
        if cached >= 0 {
          cached
        } else {
          let id = builder.intern_field(cursor.field_name().unwrap_or(""))
          cache_store(field_ids, fid, id)
          id
        }
      }
    }
    let mut flags : UInt32 = kind_bits
    if node.is_named() {
      flags = flags | @cst.FLAG_NAMED
    }
    if node.is_error() {
      flags = flags | @cst.FLAG_ERROR
    }
    if node.is_missing() {
      flags = flags | @cst.FLAG_MISSING
    }
    if node.child_count() == 0 {
      flags = flags | @cst.FLAG_LEAF
    }
    builder.open_node_raw(
      kind_id,
      field_id,
      node.start_byte(),
      node.end_byte(),
      flags,
    )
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
  let out = builder.finish()
  out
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

// ---------------------------------------------------------------------------
// Incremental lowering: Euler-slice subtree reuse.
//
// The unchanged majority of a re-parsed tree is copied from the previous CST
// as whole Euler-tour slices — one tight loop per slice, zero hashing, zero
// string interning. Only subtrees that overlap a dirty span are lowered node
// by node.
// ---------------------------------------------------------------------------

///|
/// True when `[start, end)` shares a byte with any non-empty dirty span.
fn reused_span_is_dirty(
  start : Int32,
  end : Int32,
  dirty : Array[@cst.ByteSpan],
) -> Bool {
  for span in dirty {
    if start < span.end && span.start < end {
      return true
    }
  }
  false
}

///|
/// Replace an empty (insertion/deletion-point) span with a one-byte sentinel so
/// that reuse never straddles an edit that has no width in the new source.
fn normalize_dirty_span(
  span : @cst.ByteSpan,
  source_len : Int32,
) -> @cst.ByteSpan {
  if span.start < span.end {
    span
  } else if span.start <= 0 {
    { start: 0, end: if source_len > 0 { 1 } else { 0 }, }
  } else {
    { start: span.start - 1, end: span.start, }
  }
}

///|
/// Cumulative byte delta for a new-source position: the sum of
/// `(new_len - old_len)` over every edit that lies strictly before `pos`.
fn delta_before_position(
  new_ends : Array[Int32],
  delta_after : Array[Int32],
  pos : Int32,
) -> Int32 {
  let mut delta = 0
  let mut i = 0
  let n = new_ends.length()
  while i < n && new_ends[i] <= pos {
    delta = delta_after[i]
    i = i + 1
  }
  delta
}

///|
/// Locate the old CST node of `kind_id` whose (shifted-back) span is exactly
/// `[old_start, old_end)`. `nodes_of_kind` is stored in pre-order, so starts
/// are non-decreasing and a binary search finds the first candidate.
fn find_old_subtree(
  old_cst : @cst.CstTree,
  kind_id : Int32,
  old_start : Int32,
  old_end : Int32,
) -> Int32? {
  let ids = old_cst.nodes_of_kind(kind_id)
  let n = ids.length()
  let mut lo = 0
  let mut hi = n
  while lo < hi {
    let mid = (lo + hi) / 2
    let node = old_cst.node(ids[mid])
    if node.start() < old_start {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let mut i = lo
  while i < n {
    let id = ids[i]
    let node = old_cst.node(id)
    if node.start() != old_start {
      break
    }
    if node.end() == old_end {
      return Some(id)
    }
    i = i + 1
  }
  None
}

///|
/// Lowering with unchanged-subtree reuse.
///
/// For every visited tree-sitter node, the walker first tries to prove the
/// whole subtree is byte-identical to a subtree of `old_cst`:
/// its shifted span matches an old node of the same kind, it is strictly
/// outside every dirty span, and it has the same number of nodes. When all
/// three hold, the entire Euler slice is copied in one shot and the cursor
/// never descends. Anything else falls back to node-by-node lowering, so the
/// result is node-for-node identical to [`lower_ts_tree`].
pub fn lower_ts_tree_incremental(
  source : Bytes,
  lang : @cst.LangId,
  ts_tree : @treesitter.Tree,
  old_cst : @cst.CstTree,
  disjoint_edits : ArrayView[@cst.EditDelta],
  changed_spans : Array[@cst.ByteSpan],
  is_trivia : (String) -> Bool,
) -> @cst.CstTree {
  let builder = @cst.CstBuilder::new_with_interns(
    source,
    lang,
    old_cst.kinds_table(),
    old_cst.fields_table(),
  )
  // Project old-coordinate edits into new coordinates once.
  let edit_new_ends : Array[Int32] = Array()
  let edit_delta_after : Array[Int32] = Array()
  let mut delta : Int32 = 0
  for edit in disjoint_edits {
    let new_end = edit.new_end_byte() + delta
    delta = delta + (edit.new_end_byte() - edit.old_end_byte())
    edit_new_ends.push(new_end)
    edit_delta_after.push(delta)
  }
  // Dirty spans that block reuse, with insertion/deletion points widened.
  let source_len = source.length()
  let widened : Array[@cst.ByteSpan] = Array()
  for span in changed_spans {
    widened.push(normalize_dirty_span(span, source_len))
  }
  let dirty = @cst.merge_overlapping_spans(widened)
  builder.reserve_nodes(ts_tree.root_node().descendant_count())
  let cursor = ts_tree.root_node().walk()
  let mut visiting = true
  while visiting {
    let node = cursor.node()
    let start = node.start_byte()
    let end = node.end_byte()
    let mut copied = false
    if start < end && !reused_span_is_dirty(start, end, dirty) {
      let delta = delta_before_position(edit_new_ends, edit_delta_after, start)
      let old_start = start - delta
      let old_end = end - delta
      match old_cst.kind_id(node.kind()) {
        Some(kind_id) =>
          match find_old_subtree(old_cst, kind_id, old_start, old_end) {
            Some(old_root) =>
              // Node-count guard: a structural difference that tree-sitter's
              // changed ranges missed can never be copied wholesale.
              if old_cst.node(old_root).subtree_end() - old_root ==
                node.descendant_count() {
                builder.copy_shifted_subtree(
                  old_cst,
                  old_root,
                  cursor.field_name().unwrap_or(""),
                  delta,
                )
                copied = true
              }
            None => ()
          }
        None => ()
      }
    }
    if !copied {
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
      builder.open_node(kind, field, start, end, flags)
      if cursor.goto_first_child() {
        continue
      }
      builder.close_node()
    }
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
/// Open an incremental session for a Tree-sitter language.
pub fn open_session_with_language(
  lang : @cst.LangId,
  language : @treesitter.Language,
  source : Bytes,
  is_trivia : (String) -> Bool,
) -> TsIncrementalSession raise @cst.ParseAdapterError {
  TsIncrementalSession::new(lang, language, is_trivia, source)
}
