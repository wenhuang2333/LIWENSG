///|
/// True when a node kind is a syntactic list container whose items are
/// separated by `,` / `;` (or newlines).
pub fn is_list_container_kind(name : String) -> Bool {
  if name.contains("list") ||
    name.contains("elements") ||
    name.contains("fields") ||
    name.contains("args") ||
    name.contains("deriving") {
    return true
  }
  match name {
    "arguments"
    | "parameters"
    | "params"
    | "argument_list"
    | "parameter_list"
    | "type_arguments"
    | "type_parameters"
    | "array"
    | "object"
    | "tuple"
    | "dictionary"
    | "set" => true
    _ => false
  }
}

///|
fn is_list_item_wrapper(name : String) -> Bool {
  if is_list_container_kind(name) {
    return false
  }
  name.has_suffix("_arg") ||
  name == "arg" ||
  (name.contains("element") && !name.contains("list"))
}

///|
/// Statement / declaration shells that should never be drilled through by
/// metavariable lifting.
fn is_statement_boundary(name : String) -> Bool {
  name.contains("stmt") ||
  name.contains("decl") ||
  name.contains("statement") ||
  name == "program" ||
  name == "module" ||
  name == "source_file"
}

///|
/// One element of a raw token-payload template, used when a frontend lowers a
/// construct (MoonBit `#derive(...)`) to a single opaque leaf.
pub enum RawElem {
  RLit(String)
  RSingle(String)
  RMulti(String)
}

///|
/// A pattern for a leaf whose text mixes literals and sentinels, such as
/// `(__LIWENSG_MV1_AM_PRE__, Show, __LIWENSG_MV1_AM_POST__)`.
pub struct RawTemplate {
  open : String
  close : String
  elems : Array[RawElem]
  list : Bool
}

///|
/// A compiled pattern: a parsed CST plus metavariable annotations.
pub struct PatternIr {
  tree : @cst.CstTree
  root : Int32
  strictness : @rule.MatchStrictness
  meta_single : Map[Int32, String]
  meta_multi : Map[Int32, String]
  separators : Map[Int32, String]
  raw : Map[Int32, RawTemplate]
  named_vars : Array[String]
  root_kind : String?
  expando : Char
  salt : Int32
}

///|
pub fn PatternIr::tree(self : PatternIr) -> @cst.CstTree {
  self.tree
}

///|
pub fn PatternIr::root(self : PatternIr) -> Int32 {
  self.root
}

///|
pub fn PatternIr::strictness(self : PatternIr) -> @rule.MatchStrictness {
  self.strictness
}

///|
pub fn PatternIr::root_kind(self : PatternIr) -> String? {
  self.root_kind
}

///|
pub fn PatternIr::expando(self : PatternIr) -> Char {
  self.expando
}

///|
pub fn PatternIr::salt(self : PatternIr) -> Int32 {
  self.salt
}

///|
pub fn PatternIr::has_root_metavar(self : PatternIr) -> Bool {
  self.meta_single.contains(self.root) || self.meta_multi.contains(self.root)
}

///|
pub fn PatternIr::is_meta(self : PatternIr, id : Int32) -> Bool {
  self.meta_single.contains(id) || self.meta_multi.contains(id)
}

///|
pub fn PatternIr::is_multi_meta(self : PatternIr, id : Int32) -> Bool {
  self.meta_multi.contains(id)
}

///|
pub fn PatternIr::meta_name(self : PatternIr, id : Int32) -> String? {
  match self.meta_single.get(id) {
    Some(name) => Some(name)
    None => self.meta_multi.get(id)
  }
}

///|
pub fn PatternIr::separator_of(self : PatternIr, id : Int32) -> String? {
  self.separators.get(id)
}

///|
/// Named (non-anonymous) metavariables in first-appearance order.
pub fn PatternIr::names(self : PatternIr) -> Array[String] {
  self.named_vars.copy()
}

///|
fn find_first_kind(tree : @cst.CstTree, from : Int32, kind : String) -> Int32? {
  let end = tree.node(from).subtree_end
  let mut i = from
  while i < end {
    if tree.kind_name(i) == kind {
      return Some(i)
    }
    i = i + 1
  }
  None
}

///|
fn find_named_child_by_field(
  tree : @cst.CstTree,
  parent : Int32,
  field : String,
) -> Int32? {
  let mut child = tree.node(parent).first_child_id()
  while child != @cst.NO_NODE {
    if tree.field_name(child) == field {
      return Some(child)
    }
    child = tree.node(child).next_sibling_id()
  }
  None
}

///|
fn nth_named_child(
  tree : @cst.CstTree,
  parent : Int32,
  index : Int32,
) -> Int32? {
  let kids = tree.non_trivia_children(parent)
  let mut named_count = 0
  for kid in kids {
    if tree.node(kid).is_named() {
      if named_count == index {
        return Some(kid)
      }
      named_count = named_count + 1
    }
  }
  None
}

///|
fn apply_selector_path(
  tree : @cst.CstTree,
  start : Int32,
  path : Array[@cst.SelectorStep],
) -> Int32? {
  let mut current = start
  for step in path {
    match step {
      ByKind(kind) =>
        match find_first_kind(tree, current, kind) {
          Some(id) => current = id
          None => return None
        }
      ByField(field) =>
        match find_named_child_by_field(tree, current, field) {
          Some(id) => current = id
          None => return None
        }
      ByNamedIndex(index) =>
        match nth_named_child(tree, current, index) {
          Some(id) => current = id
          None => return None
        }
    }
  }
  Some(current)
}

///|
fn select_wrapper_target(
  tree : @cst.CstTree,
  wrapper : @cst.ContextWrapper,
) -> Int32? {
  let start = match wrapper.target_kind() {
    Some(kind) =>
      match find_first_kind(tree, 0, kind) {
        Some(id) => id
        None => return None
      }
    None => 0
  }
  apply_selector_path(tree, start, wrapper.selector_path())
}

///|
fn[T : @cst.FrontendAdapter] unwrap_shell(
  fe : T,
  tree : @cst.CstTree,
  start : Int32,
  keep_semicolon : Bool,
) -> Int32 {
  let mut current = start
  while true {
    let kind = tree.kind_name(current)
    let text = tree.node_text(current)
    let trimmed = text.trim_end()
    if keep_semicolon && trimmed.has_suffix(";") {
      break
    }
    let shell = kind == "expression" ||
      kind == "program" ||
      kind == "module" ||
      kind == "source_file" ||
      @cst.FrontendAdapter::is_unwrap_shell_kind(fe, kind)
    if !shell {
      break
    }
    let kids = tree.non_trivia_children(current)
    let named : Array[Int32] = Array()
    for kid in kids {
      if tree.node(kid).is_named() {
        named.push(kid)
      }
    }
    if named.length() == 1 {
      current = named[0]
    } else {
      break
    }
  }
  current
}

///|
fn parse_bytes(text : String) -> Bytes {
  @utf8.encode(text)
}

///|
fn[T : @cst.FrontendAdapter] try_fragment(
  fe : T,
  text : String,
) -> @cst.CstTree? {
  @cst.FrontendAdapter::parse_fragment(
    fe,
    parse_bytes(text),
    @cst.FragmentHint::Expr,
  )
}

///|
fn[T : @cst.FrontendAdapter] try_wrapper(
  fe : T,
  wrapper : @cst.ContextWrapper,
  text : String,
) -> (@cst.CstTree, Int32)? {
  let full = wrapper.prefix() + text + wrapper.suffix()
  let tree = @cst.FrontendAdapter::parse(fe, parse_bytes(full)) catch {
    _ => return None
  }
  if tree.error_count() != 0 {
    return None
  }
  match select_wrapper_target(tree, wrapper) {
    Some(id) => Some((tree, id))
    None => None
  }
}

///|
/// True when `text` contains exactly one sentinel prefix and it sits at the
/// very beginning, so the whole string is a single sentinel token.
fn is_single_sentinel_text(text : String) -> Bool {
  let prefix = "__LIWENSG_MV"
  if !text.has_prefix(prefix) {
    return false
  }
  let mut count = 0
  let mut i = 0
  while i + prefix.length() <= text.length() {
    if text[i:i + prefix.length()] == prefix {
      count = count + 1
      if count > 1 {
        return false
      }
    }
    i = i + 1
  }
  count == 1
}

///|
/// Decode the sentinel text of every node in `[root, root.subtree_end)`.
fn collect_sentinels(
  tree : @cst.CstTree,
  root : Int32,
  salt : Int32,
) -> Array[(Int32, Sentinel)] {
  let out : Array[(Int32, Sentinel)] = Array()
  let end = tree.node(root).subtree_end
  let mut i = root
  while i < end {
    // A sentinel occupies one lexical token, but the token may be wrapped
    // by degenerate CST nodes (`identifier` chains, list-item wrappers)
    // whose whole text is exactly the sentinel. Such wrappers must decode
    // too. Composite nodes spanning several sentinels (e.g. the whole
    // `$A + $B` expression) must NOT: the capture would swallow the whole
    // subtree and turn the pattern root into a wildcard.
    let text = tree.node_text(i)
    if is_single_sentinel_text(text) {
      match decode_sentinel(text) {
        Some(sentinel) => out.push((i, sentinel))
        None => ()
      }
    }
    i = i + 1
  }
  let _ = salt
  out
}

///|
fn separator_of_parent(tree : @cst.CstTree, parent : Int32) -> String? {
  for kid in tree.non_trivia_children(parent) {
    let kind = tree.kind_name(kid)
    if kind == "," {
      return Some(",")
    }
    if kind == ";" {
      return Some(";")
    }
  }
  None
}

///|
fn lift_sentinel(
  tree : @cst.CstTree,
  root : Int32,
  sentinel_id : Int32,
  multi : Bool,
) -> Int32 {
  let mut current = sentinel_id
  while true {
    let parent = tree.node(current).parent_id()
    if parent == @cst.NO_NODE || parent == root {
      break
    }
    let parent_node = tree.node(parent)
    let kids = tree.non_trivia_children(parent)
    if kids.length() != 1 || kids[0] != current {
      break
    }
    // Degenerate wrappers share the exact span of their only child.
    if parent_node.start() != tree.node(current).start() ||
      parent_node.end() != tree.node(current).end() {
      break
    }
    let kind = tree.kind_name(parent)
    let can_lift = if multi {
      is_list_item_wrapper(kind)
    } else {
      !is_list_container_kind(kind) && !is_statement_boundary(kind)
    }
    if !can_lift {
      break
    }
    current = parent
  }
  current
}

///|
fn anon_name(index : Int32) -> String {
  "__anon_" + index.to_string()
}

///|
fn raw_sentinel_prefix(salt : Int32) -> String {
  "__LIWENSG_MV" + salt.to_string() + "_"
}

///|
/// Split text into alternating literal and sentinel tokens.
fn split_sentinel_tokens(text : String, salt : Int32) -> Array[(Bool, String)] {
  let prefix = raw_sentinel_prefix(salt)
  let out : Array[(Bool, String)] = []
  let mut rest = text[:]
  while rest.length() > 0 {
    match rest.find(prefix[:]) {
      Some(found) => {
        let idx = found.to_int()
        if idx > 0 {
          out.push((false, rest[:idx].to_owned()))
        }
        let after = rest[idx:]
        let from = prefix.length()
        match after[from:].find("__") {
          Some(rel) => {
            let stop = from + rel.to_int() + 2
            out.push((true, after[:stop].to_owned()))
            rest = after[stop:]
          }
          None => {
            out.push((false, after.to_owned()))
            rest = ""[:]
          }
        }
      }
      None => {
        out.push((false, rest.to_owned()))
        rest = ""[:]
      }
    }
  }
  out
}

///|
/// Split a comma-separated raw payload at top-level commas.
fn split_top_commas(text : StringView) -> Array[String] {
  let out : Array[String] = []
  let n = text.length()
  let mut start = 0
  let mut depth = 0
  let mut i = 0
  while i < n {
    let c = text.get_char(i).unwrap()
    match c {
      '(' | '[' | '{' => depth = depth + 1
      ')' | ']' | '}' => if depth > 0 { depth = depth - 1 }
      ',' =>
        if depth == 0 {
          out.push(text[start:i].to_owned().trim().to_owned())
          start = i + 1
        }
      '"' | '\'' | '`' => {
        let quote = c
        i = i + 1
        while i < n {
          let d = text.get_char(i).unwrap()
          if d == '\\' {
            i = i + 2
            continue
          }
          if d == quote {
            break
          }
          i = i + 1
        }
      }
      _ => ()
    }
    i = i + 1
  }
  out.push(text[start:n].to_owned().trim().to_owned())
  out
}

///|
/// Build a raw template for a leaf whose text embeds one or more sentinels.
fn parse_raw_template(text : String, salt : Int32) -> RawTemplate? {
  let trimmed = text.trim()
  let mut anon_index = 0
  if trimmed.has_prefix("(") && trimmed.has_suffix(")") && trimmed.length() >= 2 {
    let inner = trimmed[1:trimmed.length() - 1]
    let items = if inner.trim() == "" {
      Array()
    } else {
      split_top_commas(inner[:])
    }
    let elems : Array[RawElem] = []
    let mut ok = true
    for item in items {
      match decode_sentinel(item) {
        Some(Single(name)) => elems.push(RSingle(name))
        Some(Multi(name)) => elems.push(RMulti(name))
        Some(AnonSingle(_)) => {
          elems.push(RSingle(anon_name(anon_index)))
          anon_index = anon_index + 1
        }
        Some(AnonMulti(_)) => {
          elems.push(RMulti(anon_name(anon_index)))
          anon_index = anon_index + 1
        }
        None =>
          if item.contains("__LIWENSG_MV") {
            ok = false
          } else {
            elems.push(RLit(item))
          }
      }
    }
    if !ok {
      return None
    }
    Some({ open: "(", close: ")", elems, list: true, })
  } else {
    let tokens = split_sentinel_tokens(text, salt)
    let elems : Array[RawElem] = []
    let mut ok = true
    for token in tokens {
      let (is_sentinel, piece) = token
      if is_sentinel {
        match decode_sentinel(piece) {
          Some(Single(name)) => elems.push(RSingle(name))
          Some(Multi(name)) => elems.push(RMulti(name))
          Some(AnonSingle(_)) => {
            elems.push(RSingle(anon_name(anon_index)))
            anon_index = anon_index + 1
          }
          Some(AnonMulti(_)) => {
            elems.push(RMulti(anon_name(anon_index)))
            anon_index = anon_index + 1
          }
          None => ok = false
        }
      } else {
        elems.push(RLit(piece))
      }
    }
    if !ok {
      return None
    }
    Some({ open: "", close: "", elems, list: false, })
  }
}

///|
/// Compile a `PatternSpec` through the four-stage pipeline.
pub fn[T : @cst.FrontendAdapter] compile_pattern(
  fe : T,
  spec : @rule.PatternSpec,
) -> PatternIr raise @cst.ParseAdapterError {
  let lex = @cst.FrontendAdapter::lex_spec(fe)
  let expando = match spec.expando_char {
    Some(c) => c
    None => lex.default_expando()
  }
  let escaped = escape_pattern(lex, spec.code, expando)
  let text = escaped.text
  let mut explicit_selector = false
  let (tree, selected) = if spec.context is Some(ctx) {
    let full = if ctx.contains("$CODE") {
      ctx.replace(old="$CODE", new=text)
    } else {
      ctx
    }
    let parsed = @cst.FrontendAdapter::parse(fe, parse_bytes(full))
    if parsed.error_count() != 0 {
      raise @cst.ParseAdapterError::ParseFailed(
        lang=@cst.FrontendAdapter::lang_id(fe),
        detail="explicit context failed to parse with " +
          parsed.error_count().to_string() +
          " error(s)",
      )
    }
    let id = match spec.selector {
      Some(selector) => {
        explicit_selector = true
        match find_first_kind(parsed, 0, selector) {
          Some(id) => id
          None =>
            raise @cst.ParseAdapterError::ParseFailed(
              lang=@cst.FrontendAdapter::lang_id(fe),
              detail="selector \"" + selector + "\" not found in context",
            )
        }
      }
      None => unwrap_shell(fe, parsed, 0, false)
    }
    (parsed, id)
  } else {
    let mut chosen : (@cst.CstTree, Int32)? = None
    match try_fragment(fe, text) {
      Some(frag) =>
        if frag.error_count() == 0 && frag.node_count() > 0 {
          let id = unwrap_shell(fe, frag, 0, false)
          chosen = Some((frag, id))
        }
      None => ()
    }
    if chosen is None {
      for wrapper in @cst.FrontendAdapter::context_wrappers(fe) {
        match try_wrapper(fe, wrapper, text) {
          Some((wrapped, id)) => {
            chosen = Some((wrapped, id))
            break
          }
          None => ()
        }
      }
    }
    match chosen {
      Some(pair) => pair
      None => {
        // Last resort: parse the fragment directly (may be a statement list).
        let parsed = @cst.FrontendAdapter::parse(fe, parse_bytes(text))
        if parsed.error_count() != 0 {
          raise @cst.ParseAdapterError::ParseFailed(
            lang=@cst.FrontendAdapter::lang_id(fe),
            detail="pattern failed to parse in all contexts",
          )
        }
        let id = unwrap_shell(fe, parsed, 0, false)
        (parsed, id)
      }
    }
  }
  // Stage 3: drill through transparent shells unless an explicit selector was
  // supplied, always preserving a user-written trailing semicolon.
  let trimmed_code = spec.code.trim_end()
  let keep_semicolon = trimmed_code.has_suffix(";")
  let root = if explicit_selector {
    selected
  } else {
    unwrap_shell(fe, tree, selected, keep_semicolon)
  }
  // Stage 4: recognise sentinels, lift them through degenerate wrappers.
  let sentinels = collect_sentinels(tree, root, escaped.salt)
  let meta_single : Map[Int32, String] = Map([])
  let meta_multi : Map[Int32, String] = Map([])
  let separators : Map[Int32, String] = Map([])
  let named_vars : Array[String] = Array()
  let mut anon_index = 0
  for entry in sentinels {
    let (id, sentinel) = entry
    let multi = sentinel.is_multi()
    let lifted = lift_sentinel(tree, root, id, multi)
    let name = match sentinel {
      Single(n) | Multi(n) => {
        if !named_vars.contains(n) {
          named_vars.push(n)
        }
        n
      }
      AnonSingle(_) | AnonMulti(_) => {
        let n = anon_name(anon_index)
        anon_index = anon_index + 1
        n
      }
    }
    if multi {
      meta_multi.set(lifted, name)
      let parent = tree.node(lifted).parent_id()
      if parent != @cst.NO_NODE {
        match separator_of_parent(tree, parent) {
          Some(sep) => separators.set(lifted, sep)
          None => ()
        }
      }
    } else {
      meta_single.set(lifted, name)
    }
  }
  // Sentinels embedded inside one opaque leaf (MoonBit attribute payloads) are
  // compiled into raw templates instead of node-level metavariables.
  let raw : Map[Int32, RawTemplate] = Map([])
  let sentinel_prefix = raw_sentinel_prefix(escaped.salt)
  let end = tree.node(root).subtree_end
  let mut scan = root
  while scan < end {
    let text = tree.node_text(scan)
    if tree.children(scan).is_empty() &&
      decode_sentinel(text) is None &&
      text.contains(sentinel_prefix) {
      match parse_raw_template(text, escaped.salt) {
        Some(template) => raw.set(scan, template)
        None => ()
      }
    }
    scan = scan + 1
  }
  let root_is_meta = meta_single.contains(root) || meta_multi.contains(root)
  let root_kind = if root_is_meta { None } else { Some(tree.kind_name(root)) }
  {
    tree,
    root,
    strictness: spec.strictness,
    meta_single,
    meta_multi,
    separators,
    raw,
    named_vars,
    root_kind,
    expando,
    salt: escaped.salt,
  }
}
