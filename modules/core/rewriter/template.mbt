///|
/// One segment of a replacement template.
#derive(Eq, @debug.Debug)
pub(all) enum TemplateSeg {
  Lit(String)
  Slot(name~ : String, is_multi~ : Bool)
}

///|
fn is_template_name_char(c : Char) -> Bool {
  (c >= 'A' && c <= 'Z') ||
  (c >= 'a' && c <= 'z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
/// Split a replacement template into literal text and `$VAR` / `$$$ARGS`
/// slots. Unknown `$` sequences are preserved literally.
pub fn parse_template(template : String) -> Array[TemplateSeg] {
  let chars = template.to_array()
  let n = chars.length()
  let out : Array[TemplateSeg] = Array()
  let lit = StringBuilder()
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c == '$' {
      let mut is_multi = false
      let mut name_start = i + 1
      if i + 3 < n && chars[i + 1] == '$' && chars[i + 2] == '$' {
        is_multi = true
        name_start = i + 3
      }
      let mut j = name_start
      while j < n && is_template_name_char(chars[j]) {
        j = j + 1
      }
      if j > name_start {
        let text = lit.to_string()
        if text != "" {
          out.push(Lit(text))
        }
        lit.reset()
        out.push(Slot(name=String::from_array(chars[name_start:j]), is_multi=is_multi))
        i = j
        continue
      }
    }
    lit.write_char(c)
    i = i + 1
  }
  let tail = lit.to_string()
  if tail != "" {
    out.push(Lit(tail))
  }
  out
}

///|
/// Names referenced by a template, in first-appearance order.
pub fn template_references(template : String) -> Array[String] {
  let out : Array[String] = Array()
  for seg in parse_template(template) {
    match seg {
      Lit(_) => ()
      Slot(name~, ..) =>
        if !out.contains(name) {
          out.push(name)
        }
    }
  }
  out
}

///|
/// Parenthesis/group wrappers that are transparent for capture rendering.
/// `$X` bound to `(a + b)` renders as `a + b`, so nested rewrites never
/// accumulate redundant parentheses.
fn is_paren_group_kind(kind : String) -> Bool {
  kind == "group_expr" ||
  kind == "parenthesized_expression" ||
  kind == "parenthesized" ||
  kind == "grouped_expression"
}

///|
/// A syntactic wrapper holding exactly one meaningful item (MoonBit wraps
/// the inside of `( ... )` in a `tuple_element_list`).
fn is_single_item_wrapper_kind(kind : String) -> Bool {
  kind == "tuple_element_list" ||
  kind == "element_list" ||
  kind == "parenthesized_list"
}

///|
fn sole_named_child(tree : @cst.CstTree, id : Int32) -> Int32? {
  let mut found : Int32? = None
  let mut count = 0
  for child in tree.non_trivia_children(id) {
    if tree.node(child).is_named() {
      count = count + 1
      found = Some(child)
    }
  }
  if count == 1 {
    found
  } else {
    None
  }
}

///|
/// Strip transparent parenthesis wrappers from a captured node.
pub fn unwrap_capture_node(tree : @cst.CstTree, id : Int32) -> Int32 {
  let mut current = id
  let mut depth = 0
  while depth < 32 && is_paren_group_kind(tree.kind_name(current)) {
    match sole_named_child(tree, current) {
      Some(inner) => {
        let mut next = inner
        while is_single_item_wrapper_kind(tree.kind_name(next)) {
          match sole_named_child(tree, next) {
            Some(deeper) => next = deeper
            None => break
          }
        }
        if next == current {
          break
        }
        current = next
        depth = depth + 1
      }
      None => break
    }
  }
  current
}

///|
/// The exact source text bound to a capture.
pub fn capture_text(
  capture : @matcher.Capture,
  tree : @cst.CstTree,
) -> String {
  match capture {
    @matcher.Single(id) => tree.node_text(unwrap_capture_node(tree, id))
    @matcher.Multi(nodes~, span~, separator~) =>
      match span {
        Some(value) => tree.text_of_span(value)
        None => {
          if nodes.is_empty() {
            ""
          } else {
            let sep = match separator {
              Some(value) => value
              None => " "
            }
            let parts : Array[String] = Array()
            for node in nodes {
              parts.push(tree.node_text(node))
            }
            parts.join(sep)
          }
        }
      }
    @matcher.RawText(text~) => text
    @matcher.RawMulti(items~) => items.join(", ")
  }
}

///|
/// The absolute byte span of a capture, when it is node-backed.
pub fn capture_span(
  capture : @matcher.Capture,
  tree : @cst.CstTree,
) -> @cst.ByteSpan? {
  match capture {
    @matcher.Single(id) =>
      Some(tree.node(unwrap_capture_node(tree, id)).span())
    @matcher.Multi(span~, ..) => span
    @matcher.RawText(_) | @matcher.RawMulti(_) => None
  }
}

///|
/// Interpolate `$VAR` / `$$$ARGS` into a diagnostic message template.
pub fn render_message(
  template : String,
  tree : @cst.CstTree,
  captures : Map[String, @matcher.Capture],
) -> String {
  let buf = StringBuilder()
  for seg in parse_template(template) {
    match seg {
      Lit(text) => buf.write_string(text)
      Slot(name~, ..) =>
        match captures.get(name) {
          Some(capture) => buf.write_string(capture_text(capture, tree))
          None => ()
        }
    }
  }
  buf.to_string()
}
