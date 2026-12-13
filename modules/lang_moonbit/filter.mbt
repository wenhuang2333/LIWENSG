///|
/// Labels that duplicate an already-emitted physical child and must never be
/// pushed into the arena (they share the same span and would break the span
/// monotonicity invariant).
fn is_skipped_label(label : String) -> Bool {
  if label.has_prefix("semantic_") {
    return true
  }
  match label {
    "consumed_by_docstring"
    | "leading_blank_line"
    | "trailing_blank_line"
    | "faked" => true
    _ => false
  }
}

///|
/// Pure enum-shape markers emitted by `untyped_cst` that carry no source text
/// of their own.
fn is_pure_marker(kind : @node.NodeKind) -> Bool {
  match kind {
    ListComprehensionKind_For
    | ListComprehensionKind_ForEach
    | Comment_LeadingBlankLine
    | Comment_TrailingBlankLine
    | Comment_ConsumedByDocstring
    | Comment_Content => true
    _ => false
  }
}

///|
/// True when a child must be dropped before entering the CST arena.
pub fn should_skip_child(label : String?, kind : @node.NodeKind) -> Bool {
  let label_skip = match label {
    Some(l) => is_skipped_label(l)
    None => false
  }
  label_skip ||
  kind.is_syntax_flag() ||
  kind.is_scalar_value() ||
  kind.is_decl_body() ||
  kind.is_dot_dot_binder() ||
  kind.is_constructor_extra_info() ||
  is_pure_marker(kind)
}

///|
/// Map a `untyped_cst` child edge label to a normalized field name.
pub fn normalize_field(parent_kind : String, label : String) -> String {
  match parent_kind {
    "fn_decl" =>
      match label {
        "vis" => "visibility"
        "name" => "name"
        "params" => "params"
        "body" => "body"
        "type_" => "return_type"
        "error" => "error_type"
        _ => label
      }
    "call_expr" =>
      match label {
        "func" => "callee"
        "arg" => "arguments"
        _ => label
      }
    "dot_call_expr" =>
      match label {
        "self_" => "receiver"
        "field" => "method"
        "arg" => "arguments"
        _ => label
      }
    "binary_expr" | "pipe_expr" | "rev_pipe_expr" =>
      match label {
        "lhs" => "left"
        "op" | "operator" => "operator"
        "rhs" => "right"
        _ => label
      }
    "if_expr" =>
      match label {
        "cond" => "condition"
        "body" | "expr" => "consequence"
        "else_" => "alternative"
        _ => label
      }
    "match_expr" =>
      match label {
        "expr" => "scrutinee"
        "body" => "arms"
        _ => label
      }
    "match_arm" =>
      match label {
        "pattern" => "pattern"
        "cond" => "guard"
        "body" => "body"
        _ => label
      }
    "for_expr" | "while_expr" | "for_each_expr" =>
      match label {
        "cond" => "condition"
        "body" => "body"
        "continue" => "continue_block"
        _ => label
      }
    "labelled_arg" | "labelled_pun_arg" | "labelled_option_arg" =>
      match label {
        "name" => "label"
        "expr" => "value"
        _ => label
      }
    _ => label
  }
}
