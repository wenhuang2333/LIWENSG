///|
priv struct LowerFrame {
  node : @node.CstNode
  kind_name : String
  mut next_child : Int32
  start : Int32
  end : Int32
  mut prev_end : Int32
}

///|
fn clamp32(value : Int32, limit : Int32) -> Int32 {
  if value < 0 {
    0
  } else if value > limit {
    limit
  } else {
    value
  }
}

///|
fn utf8_text(source : Bytes, start : Int32, end : Int32) -> String {
  let s = clamp32(start, source.length())
  let e = clamp32(end, source.length())
  if e <= s {
    ""
  } else {
    @utf8.decode_lossy(source[s:e])
  }
}

///|
fn kind_name_for(node : @node.CstNode, text : String) -> String {
  match node.kind {
    Expr_Function =>
      if node.has_child_kind(fn(k) { k is FnKind_Arrow }) {
        "arrow_expr"
      } else {
        "fn_expr"
      }
    Parameter_Positional =>
      if node.has_child_label("type_") || node.has_child_label("type") {
        "param_positional"
      } else {
        "param_positional_untyped"
      }
    Syntax_Token(tk) => token_kind_name(Show::to_string(tk), text)
    _ => normalize_kind(node.kind)
  }
}

///|
fn compute_flags(label : String?, node : @node.CstNode) -> UInt32 {
  let mut flags : UInt32 = 0U
  let label_trivia = match label {
    Some("trivia") => true
    _ => false
  }
  let is_trivia = label_trivia ||
    node.kind is Comment_Ownline ||
    node.kind is Comment_InlineTrailing ||
    (node.kind is Syntax_Token(tk) && Show::to_string(tk) == "COMMENT")
  if is_trivia {
    flags = flags | @cst.FLAG_TRIVIA
  }
  if node.kind is Error || node.kind is Syntax_Unexpected(_) {
    flags = flags | @cst.FLAG_ERROR
  }
  if node.kind is Missing ||
    node.kind is Expr_MissingExpr ||
    node.kind is Pattern_MissingPattern ||
    node.kind is Type_MissingType {
    flags = flags | @cst.FLAG_MISSING
  }
  if !is_trivia && !node.kind.is_syntax_token() {
    flags = flags | @cst.FLAG_NAMED
  }
  flags
}

///|
fn is_error_like(node : @node.CstNode) -> Bool {
  node.kind is Error ||
  node.kind is Missing ||
  node.kind is Syntax_Unexpected(_) ||
  node.kind is Expr_MissingExpr ||
  node.kind is Pattern_MissingPattern ||
  node.kind is Type_MissingType
}

///|
/// Lower one `untyped_cst` root into a unified CST arena with an explicit
/// traversal stack (safe for 300+ level nesting on Wasm/JS).
pub fn lower_parse_root(
  root : @node.CstNode,
  source : Bytes,
  lang : @cst.LangId,
  map : @cst.Utf16ToUtf8Map,
  diagnostic_count : Int32,
) -> @cst.CstTree {
  let builder = @cst.CstBuilder::new(source, lang)
  let limit = source.length()
  let (root_u_start, root_u_end) = root.source_span
  let rs = clamp32(map.to_utf8(root_u_start), limit)
  let re = clamp32(map.to_utf8(root_u_end), limit)
  let root_text = utf8_text(source, rs, re)
  let root_kind = kind_name_for(root, root_text)
  builder.open_node(root_kind, "", rs, re, compute_flags(None, root))
  let stack : Array[LowerFrame] = Array()
  stack.push({
    node: root,
    kind_name: root_kind,
    next_child: 0,
    start: rs,
    end: re,
    prev_end: rs,
  })
  while !stack.is_empty() {
    let top = stack[stack.length() - 1]
    if top.next_child.to_int() < top.node.children.length() {
      let idx = top.next_child.to_int()
      top.next_child = top.next_child + 1
      let (label_opt, child) = top.node.children[idx]
      let label = match label_opt {
        Some(l) => Some(l)
        None => None
      }
      if should_skip_child(label, child.kind) {
        continue
      }
      let (u_start, u_end) = child.source_span
      let cs = clamp32(map.to_utf8(u_start), limit)
      let ce = clamp32(map.to_utf8(u_end), limit)
      let monotonic = top.start <= cs &&
        cs <= ce &&
        ce <= top.end &&
        cs >= top.prev_end
      if !monotonic {
        if is_error_like(child) {
          builder.add_external_errors(1)
        }
        continue
      }
      let text = utf8_text(source, cs, ce)
      let kind_name = kind_name_for(child, text)
      let field = match label {
        Some(l) => normalize_field(top.kind_name, l)
        None => ""
      }
      builder.open_node(kind_name, field, cs, ce, compute_flags(label, child))
      top.prev_end = ce
      stack.push({
        node: child,
        kind_name,
        next_child: 0,
        start: cs,
        end: ce,
        prev_end: cs,
      })
    } else {
      builder.close_node()
      let _ = stack.pop()
    }
  }
  if diagnostic_count > 0 && builder.error_count() == 0 {
    builder.add_external_errors(diagnostic_count)
  }
  builder.finish()
}
