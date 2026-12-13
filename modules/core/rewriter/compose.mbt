///|
fn referenced_names(
  template : String,
  transforms : Map[String, @rule.TransformOp],
) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  for name in template_references(template) {
    out.set(name, true)
  }
  for name, op in transforms {
    out.set(name, true)
    out.set(transform_source_name(op), true)
  }
  out
}

///|
/// Apply a set of already-composed child patches inside one capture span.
fn apply_patches_within(
  source : Bytes,
  cap : @cst.ByteSpan,
  patches : Array[TextPatch],
) -> Bytes {
  let sorted = patches.copy()
  sorted.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  let buffer = @buffer.Buffer::Buffer(capacity=cap.length())
  let mut cursor = cap.start
  for patch in sorted {
    let mut start = patch.span.start
    let mut stop = patch.span.end
    if start < cap.start {
      start = cap.start
    }
    if stop > cap.end {
      stop = cap.end
    }
    if start < cursor || stop < start {
      continue
    }
    if cursor < start {
      buffer.write_bytesview(source[cursor.to_int():start.to_int()])
    }
    buffer.write_bytesview(patch.replacement[:])
    cursor = stop
  }
  if cursor < cap.end {
    buffer.write_bytesview(source[cursor.to_int():cap.end.to_int()])
  }
  buffer.to_bytes()
}

///|
/// Apply disjoint top-level patches to a source byte stream.
pub fn apply_disjoint_patches(
  source : Bytes,
  patches : Array[TextPatch],
) -> Bytes {
  if patches.is_empty() {
    return source
  }
  let sorted = patches.copy()
  sorted.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  let buffer = @buffer.Buffer::Buffer(capacity=source.length())
  let mut cursor : Int32 = 0
  for patch in sorted {
    if patch.span.start < cursor {
      continue
    }
    if cursor < patch.span.start {
      buffer.write_bytesview(source[cursor.to_int():patch.span.start.to_int()])
    }
    buffer.write_bytesview(patch.replacement[:])
    cursor = patch.span.end
  }
  if cursor < source.length() {
    buffer.write_bytesview(source[cursor.to_int():source.length().to_int()])
  }
  buffer.to_bytes()
}

///|
/// Recursively render one forest node into a top-level text patch.
fn compose_edit_node(
  source : Bytes,
  tree : @cst.CstTree,
  entries : Array[ForestEntry],
  index : Int32,
) -> TextPatch? {
  let edit = entries[index].edit
  let referenced = referenced_names(edit.template, edit.transforms)
  // Group child edits by the capture variable that contains them.
  let buckets : Map[String, Array[Int32]] = Map([])
  for child_index in entries[index].children {
    let child = entries[child_index].edit
    match find_capture_var(edit, child.span, tree, false) {
      Some(name) =>
        if referenced.contains(name) {
          let bucket = match buckets.get(name) {
            Some(existing) => existing
            None => {
              let created : Array[Int32] = Array()
              buckets.set(name, created)
              created
            }
          }
          bucket.push(child_index)
        }
      None => ()
    }
  }
  // Raw capture text seeds.
  let base_text : Map[String, String] = Map([])
  for name, capture in edit.captures {
    base_text.set(name, capture_text(capture, tree))
  }
  // Compose nested edits into each referenced capture.
  for name, child_indices in buckets {
    match edit.captures.get(name) {
      Some(capture) =>
        match capture_span(capture, tree) {
          Some(cap_span) => {
            let inner_patches : Array[TextPatch] = Array()
            for child_index in child_indices {
              match compose_edit_node(source, tree, entries, child_index) {
                Some(patch) => inner_patches.push(patch)
                None => ()
              }
            }
            let inner = apply_patches_within(source, cap_span, inner_patches)
            base_text.set(name, @utf8.decode_lossy(inner[:]))
          }
          None => ()
        }
      None => ()
    }
  }
  let resolved = eval_transforms_from(base_text, edit.transforms)
  let segments = parse_template(edit.template)
  let pieces : Array[String] = Array()
  let is_literal : Array[Bool] = Array()
  let is_multi : Array[Bool] = Array()
  let widths : Array[Int32] = Array()
  let line_index = tree.line_index()
  for segment in segments {
    match segment {
      Lit(text) => {
        pieces.push(text)
        is_literal.push(true)
        is_multi.push(false)
        widths.push(0)
      }
      Slot(name~, is_multi=multi) => {
        let text = match resolved.get(name) {
          Some(value) => value
          None => ""
        }
        let width = if edit.transforms.contains(name) {
          0
        } else {
          match edit.captures.get(name) {
            Some(capture) =>
              match capture_span(capture, tree) {
                Some(span) =>
                  capture_start_indent_width(source, span.start, line_index)
                None => 0
              }
            None => 0
          }
        }
        pieces.push(text)
        is_literal.push(false)
        is_multi.push(multi)
        widths.push(width)
      }
    }
  }
  clean_empty_multi_delimiters(pieces, is_literal, is_multi)
  let raw = StringBuilder()
  let origins : Array[SlotOrigin] = Array()
  let mut offset = 0
  let mut i = 0
  while i < pieces.length() {
    if !is_literal[i] {
      origins.push({
        start: offset,
        end: offset + pieces[i].length(),
        w_src: widths[i],
      })
    }
    raw.write_string(pieces[i])
    offset = offset + pieces[i].length()
    i = i + 1
  }
  let base_indent = line_indent_string(source, edit.span.start, line_index)
  let rendered = reindent_replacement(
    raw.to_string(),
    origins,
    base_indent,
    line_index.line_ending(),
  )
  Some({
    rule_id: edit.rule_id,
    span: edit.span,
    replacement: @utf8.encode(rendered),
    node_id: edit.node_id,
    node_hash: edit.node_hash,
    context_hash: edit.context_hash,
  })
}

///|
/// Sort, build the containment forest, compose nested edits and emit the final
/// top-level disjoint patches plus the candidates deferred to the next round.
pub fn resolve_and_compose(
  source : Bytes,
  tree : @cst.CstTree,
  candidates : Array[CandidateEdit],
) -> (Array[TextPatch], Array[CandidateEdit]) {
  let (entries, roots, deferred) = build_containment_forest(candidates, tree)
  let patches : Array[TextPatch] = Array()
  let deferred_out = deferred
  for root in roots {
    match compose_edit_node(source, tree, entries, root) {
      Some(patch) => patches.push(patch)
      None => deferred_out.push(entries[root].edit)
    }
  }
  patches.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  (patches, deferred_out)
}

///|
/// Translate a set of byte spans across a disjoint patch set applied at once.
pub fn translate_spans_across_patches(
  spans : Array[@cst.ByteSpan],
  patches : Array[TextPatch],
) -> Array[@cst.ByteSpan] {
  let sorted = patches.copy()
  sorted.sort_by(fn(a, b) { a.span.start.compare(b.span.start) })
  let out : Array[@cst.ByteSpan] = Array()
  for span in spans {
    let start = span.start
    let stop = span.end
    let mut delta : Int32 = 0
    let mut mapped = false
    for patch in sorted {
      if patch.span.end <= start {
        delta = delta + (patch.replacement.length() - patch.span.length())
      } else if patch.span.start >= stop {
        break
      } else {
        let new_start = patch.span.start + delta
        out.push(
          @cst.ByteSpan::new(new_start, new_start + patch.replacement.length()),
        )
        mapped = true
        break
      }
    }
    if !mapped {
      out.push(@cst.ByteSpan::new(start + delta, stop + delta))
    }
  }
  out
}

///|
/// Translate an earlier patch's span forward into the coordinate system after
/// applying `patches`.
pub fn translate_patch_across(
  start : Int32,
  stop : Int32,
  patches : Array[TextPatch],
) -> @cst.ByteSpan {
  let translated = translate_spans_across_patches(
    [@cst.ByteSpan::new(start, stop)],
    patches,
  )
  translated[0]
}
