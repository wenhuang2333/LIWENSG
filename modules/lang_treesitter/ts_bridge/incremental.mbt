///|
/// A Tree-sitter incremental reparse session.
///
/// `apply_edits_and_reparse` applies every `InputEdit` in *reverse* source
/// order against a clone of the previous tree, so each edit's coordinates are
/// still those of the original old source (no dynamic row/column bookkeeping
/// is needed). It then unions `Tree::changed_ranges` with the new byte spans of
/// the applied patches, guaranteeing that same-structure text edits are never
/// missed.
pub struct TsIncrementalSession {
  lang : @cst.LangId
  language : @treesitter.Language
  is_trivia : (String) -> Bool
  mut current_bytes : Bytes
  mut current_ts_tree : @treesitter.Tree
  mut current_cst : @cst.CstTree
}

///|
pub fn TsIncrementalSession::new(
  lang : @cst.LangId,
  language : @treesitter.Language,
  is_trivia : (String) -> Bool,
  initial_source : Bytes,
) -> TsIncrementalSession raise @cst.ParseAdapterError {
  let ts_tree = parse_full(lang, language, initial_source)
  let cst = lower_ts_tree(initial_source, lang, ts_tree, is_trivia)
  {
    lang,
    language,
    is_trivia,
    current_bytes: initial_source,
    current_ts_tree: ts_tree,
    current_cst: cst,
  }
}

///|
pub impl @cst.IncrementalSession for TsIncrementalSession with fn current_tree(
  self,
) {
  self.current_cst
}

///|
pub impl @cst.IncrementalSession for TsIncrementalSession with fn apply_edits_and_reparse(
  self,
  disjoint_edits,
  next_bytes,
) {
  let old_line_idx = self.current_cst.line_index()
  let edited_old = self.current_ts_tree.clone()
  let mut i = disjoint_edits.length() - 1
  while i >= 0 {
    let edit = disjoint_edits[i]
    let (sr, sc) = old_line_idx.byte_to_ts_point(edit.start_byte())
    let (orow, ocol) = old_line_idx.byte_to_ts_point(edit.old_end_byte())
    let (nr, nc) = @cst.advance_ts_point((sr, sc), edit.replacement())
    let ts_edit : @treesitter.InputEdit = {
      start_byte: edit.start_byte(),
      old_end_byte: edit.old_end_byte(),
      new_end_byte: edit.new_end_byte(),
      start_position: @treesitter.Point::new(sr, sc),
      old_end_position: @treesitter.Point::new(orow, ocol),
      new_end_position: @treesitter.Point::new(nr, nc),
    }
    edited_old.edit(ts_edit)
    i = i - 1
  }
  let new_ts_tree = parse_full(
    self.lang,
    self.language,
    next_bytes,
    old_tree=edited_old,
  )
  let raw_ranges = edited_old.changed_ranges(new_ts_tree)
  let changed : Array[@cst.ByteSpan] = Array()
  for range in raw_ranges {
    let span : @cst.ByteSpan = { start: range.start_byte, end: range.end_byte, }
    changed.push(span)
  }
  let mut delta : Int32 = 0
  for edit in disjoint_edits {
    let new_start = edit.start_byte() + delta
    let new_end = edit.new_end_byte() + delta
    let span : @cst.ByteSpan = { start: new_start, end: new_end, }
    changed.push(span)
    delta = delta + (edit.new_end_byte() - edit.old_end_byte())
  }
  let merged_dirty = @cst.merge_overlapping_spans(changed)
  let new_cst = lower_ts_tree_incremental(
    next_bytes,
    self.lang,
    new_ts_tree,
    self.current_cst,
    disjoint_edits,
    changed,
    self.is_trivia,
  )
  self.current_bytes = next_bytes
  self.current_ts_tree = new_ts_tree
  self.current_cst = new_cst
  { tree: new_cst, changed_ranges: merged_dirty, used_incremental: true, }
}
