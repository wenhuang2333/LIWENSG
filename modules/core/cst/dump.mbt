///|
fn flags_to_string(flags : UInt32) -> String {
  let sb = StringBuilder()
  let mut first = true
  for
    (flag, name) in [
      (FLAG_NAMED, "NAMED"),
      (FLAG_TRIVIA, "TRIVIA"),
      (FLAG_ERROR, "ERROR"),
      (FLAG_MISSING, "MISSING"),
      (FLAG_LEAF, "LEAF"),
    ] {
    if (flags & flag) != 0U {
      if !first {
        sb.write_string("|")
      }
      sb.write_string(name)
      first = false
    }
  }
  sb.to_string()
}

///|
fn escape_preview(text : String, limit : Int32) -> String {
  let sb = StringBuilder()
  let mut count = 0
  for ch in text {
    if count >= limit {
      sb.write_string("...")
      break
    }
    if ch == '\n' {
      sb.write_string("\\n")
    } else if ch == '\r' {
      sb.write_string("\\r")
    } else if ch == '\t' {
      sb.write_string("\\t")
    } else if ch == '"' {
      sb.write_string("\\\"")
    } else {
      sb.write_char(ch)
    }
    count = count + 1
  }
  sb.to_string()
}

///|
/// Render a readable S-expression-like CST dump (non-recursive).
pub fn dump_cst_sexp(tree : CstTree) -> String {
  let sb = StringBuilder()
  let n = tree.node_count()
  if n == 0 {
    return "<empty cst>\n"
  }
  let ends : Array[Int32] = Array()
  let mut i = 0
  let mut depth = 0
  while i < n {
    let node = tree.node(i.to_int())
    for _ in 0..<depth {
      sb.write_string("  ")
    }
    let field = tree.fields.name_of(node.field_id)
    if field != "" {
      sb.write_string(field)
      sb.write_string(": ")
    }
    sb.write_string(tree.kinds.name_of(node.kind_id))
    sb.write_string(" [")
    sb.write_string(node.start.to_string())
    sb.write_string("..")
    sb.write_string(node.end.to_string())
    sb.write_string(")")
    let flag_text = flags_to_string(node.flags)
    if flag_text != "" {
      sb.write_string(" ")
      sb.write_string(flag_text)
    }
    if node.first_child == NO_NODE {
      sb.write_string(" \"")
      sb.write_string(escape_preview(tree.node_text(i.to_int()), 40))
      sb.write_string("\"")
    }
    sb.write_string("\n")
    if node.first_child != NO_NODE {
      ends.push(node.subtree_end)
      depth = depth + 1
    }
    i = i + 1
    while !ends.is_empty() && i >= ends[ends.length() - 1].to_int() {
      let _ = ends.pop()
      depth = depth - 1
    }
  }
  sb.to_string()
}

///|
/// Dump the original source text that the CST was built from.
pub fn dump_cst_text(tree : CstTree) -> String {
  @utf8.decode_lossy(tree.source[:])
}
