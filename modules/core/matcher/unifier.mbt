///|
/// One element of a compiled pattern's effective child sequence.
priv enum PatElem {
  Node(Int32)
  SingleMeta(Int32, String)
  MultiMeta(String, String?)
}

///|
fn strict_ast_level(s : @rule.MatchStrictness) -> Bool {
  match s {
    @rule.Ast | @rule.Relaxed | @rule.Signature => true
    _ => false
  }
}

///|
fn is_transparent_shell_kind(kind : String) -> Bool {
  kind == "parenthesized_expression" ||
  kind == "group_expr" ||
  kind == "parenthesized" ||
  kind == "grouped_expression"
}

///|
fn relax_unwrap(tree : @cst.CstTree, id : Int32) -> Int32 {
  let mut current = id
  while is_transparent_shell_kind(tree.kind_name(current)) {
    let kids = tree.non_trivia_children(current)
    if kids.length() == 1 {
      current = kids[0]
    } else {
      break
    }
  }
  current
}

///|
/// Effective pattern children for a node under the given strictness.
fn pattern_children(ir : PatternIr, node : Int32) -> Array[PatElem] {
  let tree = ir.tree
  let list_like = is_list_container_kind(tree.kind_name(node))
  let ast_level = strict_ast_level(ir.strictness)
  let cst = ir.strictness is @rule.Cst
  let out : Array[PatElem] = Array()
  for child in tree.children(node) {
    if !cst && tree.node(child).is_trivia() {
      continue
    }
    if ir.meta_multi.contains(child) {
      out.push(MultiMeta(ir.meta_multi[child], ir.separators.get(child)))
      continue
    }
    if ir.meta_single.contains(child) {
      out.push(SingleMeta(child, ir.meta_single[child]))
      continue
    }
    let kind = tree.kind_name(child)
    if list_like && (kind == "," || kind == ";") {
      continue
    }
    if ast_level && !tree.node(child).is_named() {
      continue
    }
    out.push(Node(child))
  }
  out
}

///|
/// Effective target children for a node under the given strictness.
fn target_children(
  tree : @cst.CstTree,
  node : Int32,
  strictness : @rule.MatchStrictness,
) -> Array[Int32] {
  let list_like = is_list_container_kind(tree.kind_name(node))
  let ast_level = strict_ast_level(strictness)
  let cst = strictness is @rule.Cst
  let out : Array[Int32] = Array()
  for child in tree.children(node) {
    if !cst && tree.node(child).is_trivia() {
      continue
    }
    let kind = tree.kind_name(child)
    if list_like && (kind == "," || kind == ";") {
      continue
    }
    if ast_level && !tree.node(child).is_named() {
      continue
    }
    out.push(child)
  }
  out
}

///|
/// Exact leaf-text equality across the pattern tree and the target tree.
fn text_eq_across(
  ptree : @cst.CstTree,
  a : Int32,
  tree : @cst.CstTree,
  b : Int32,
) -> Bool {
  ptree.node_text(a) == tree.node_text(b)
}

///|
fn future_binding_sig(
  ir : PatternIr,
  pats : Array[PatElem],
  pi : Int32,
  env : MetaEnv,
) -> UInt64 {
  let mut sig = 0UL
  for j = pi; j < pats.length(); j = j + 1 {
    let name = match pats[j] {
      Node(_) => None
      SingleMeta(_, n) => Some(n)
      MultiMeta(n, _) => Some(n)
    }
    match name {
      Some(n) =>
        match env.lookup(n) {
          Some(capture) =>
            match capture {
              Single(id) => {
                let term = (id.to_uint64() + 1UL) * 0x9E3779B185EBCA87UL
                sig = sig ^ term
              }
              Multi(nodes~, ..) => {
                let first = if nodes.is_empty() {
                  0UL
                } else {
                  (nodes[0].to_uint64() + 1UL) * 0xC2B2AE3D27D4EB4FUL
                }
                let last = if nodes.is_empty() {
                  0UL
                } else {
                  nodes[nodes.length() - 1].to_uint64() * 0x165667B19E3779F9UL
                }
                sig = sig ^ first ^ last
              }
              RawText(_) | RawMulti(_) => ()
            }
          None => ()
        }
      None => ()
    }
  }
  let _ = ir
  sig
}

///|
/// Bind (or unify) one metavariable pattern node against a target node.
fn bind_meta(
  ir : PatternIr,
  tree : @cst.CstTree,
  pu : Int32,
  tu : Int32,
  env : MetaEnv,
) -> Bool {
  let name = ir.meta_name(pu).unwrap()
  if ir.is_multi_meta(pu) {
    return match env.lookup(name) {
      Some(Multi(nodes~, ..)) =>
        nodes.length() == 1 && structural_eq(tree, nodes[0], tu)
      Some(Single(_)) | Some(RawText(_)) | Some(RawMulti(_)) => false
      None => {
        env.bind(
          name,
          Multi(nodes=[tu], span=Some(tree.node(tu).span()), separator=None),
        )
        true
      }
    }
  }
  match env.lookup(name) {
    Some(Single(prev)) => structural_eq(tree, prev, tu)
    Some(Multi(_, ..)) | Some(RawText(_)) | Some(RawMulti(_)) => false
    None => {
      env.bind(name, Single(tu))
      true
    }
  }
}

///|
fn raw_capture_equal(a : Capture, b : Capture) -> Bool {
  match a {
    RawText(text=x) =>
      match b {
        RawText(text=y) => x == y
        _ => false
      }
    RawMulti(items=xs) =>
      match b {
        RawMulti(items=ys) =>
          if xs.length() != ys.length() {
            false
          } else {
            let mut equal = true
            for i = 0; i < xs.length(); i = i + 1 {
              if xs[i] != ys[i] {
                equal = false
                break
              }
            }
            equal
          }
        _ => false
      }
    _ => false
  }
}

///|
fn raw_bind(env : MetaEnv, name : String, capture : Capture) -> Bool {
  match env.lookup(name) {
    Some(prev) => raw_capture_equal(prev, capture)
    None => {
      env.bind(name, capture)
      true
    }
  }
}

///|
fn match_raw_list(
  elems : Array[RawElem],
  ei : Int32,
  items : Array[String],
  ii : Int32,
  env : MetaEnv,
  budget : MatchBudget,
) -> Bool {
  if !budget.tick() {
    return false
  }
  if ei == elems.length() {
    return ii == items.length()
  }
  match elems[ei] {
    RLit(literal) =>
      ii < items.length() &&
      items[ii] == literal &&
      match_raw_list(elems, ei + 1, items, ii + 1, env, budget)
    RSingle(name) => {
      if ii >= items.length() {
        return false
      }
      let cp = env.checkpoint()
      let ok = raw_bind(env, name, RawText(text=items[ii])) &&
        match_raw_list(elems, ei + 1, items, ii + 1, env, budget)
      if !ok {
        env.rollback(cp)
      }
      ok
    }
    RMulti(name) => {
      let mut k = 0
      while ii + k <= items.length() {
        let captured : Array[String] = []
        let mut j = ii
        while j < ii + k {
          captured.push(items[j])
          j = j + 1
        }
        let cp = env.checkpoint()
        let ok = raw_bind(env, name, RawMulti(items=captured)) &&
          match_raw_list(elems, ei + 1, items, ii + k, env, budget)
        if ok {
          return true
        }
        env.rollback(cp)
        k = k + 1
      }
      false
    }
  }
}

///|
fn match_raw_glob(
  elems : Array[RawElem],
  ei : Int32,
  text : StringView,
  pos : Int32,
  env : MetaEnv,
  budget : MatchBudget,
) -> Bool {
  if !budget.tick() {
    return false
  }
  let n = text.length()
  if ei == elems.length() {
    return pos == n
  }
  match elems[ei] {
    RLit(literal) => {
      let stop = pos + literal.length()
      stop <= n &&
      text[pos:stop].to_owned() == literal &&
      match_raw_glob(elems, ei + 1, text, stop, env, budget)
    }
    RSingle(name) => {
      let mut stop = pos + 1
      while stop <= n {
        let cp = env.checkpoint()
        let capture = text[pos:stop].to_owned().trim().to_owned()
        let ok = raw_bind(env, name, RawText(text=capture)) &&
          match_raw_glob(elems, ei + 1, text, stop, env, budget)
        if ok {
          return true
        }
        env.rollback(cp)
        stop = stop + 1
      }
      false
    }
    RMulti(name) => {
      let mut stop = pos
      while stop <= n {
        let cp = env.checkpoint()
        let capture = text[pos:stop].to_owned().trim().to_owned()
        let ok = raw_bind(env, name, RawMulti(items=[capture])) &&
          match_raw_glob(elems, ei + 1, text, stop, env, budget)
        if ok {
          return true
        }
        env.rollback(cp)
        stop = stop + 1
      }
      false
    }
  }
}

///|
fn match_raw_template(
  template : RawTemplate,
  target_text : String,
  env : MetaEnv,
  budget : MatchBudget,
) -> Bool {
  if template.list {
    let trimmed = target_text.trim()
    if !trimmed.has_prefix(template.open) ||
      !trimmed.has_suffix(template.close) ||
      trimmed.length() < template.open.length() + template.close.length() {
      return false
    }
    let open_len = template.open.length()
    let close_len = template.close.length()
    let inner = trimmed[open_len:trimmed.length() - close_len]
    let items = if inner.trim() == "" {
      Array()
    } else {
      split_top_commas(inner[:])
    }
    match_raw_list(template.elems, 0, items, 0, env, budget)
  } else {
    match_raw_glob(template.elems, 0, target_text[:], 0, env, budget)
  }
}

///|
/// Match one pattern node against one target node.
pub fn match_node(
  ir : PatternIr,
  tree : @cst.CstTree,
  pu : Int32,
  tu : Int32,
  env : MetaEnv,
  budget : MatchBudget,
) -> Bool {
  if !budget.tick() {
    return false
  }
  // Metavariables match any node; repeated occurrences unify structurally.
  if ir.is_meta(pu) {
    return bind_meta(ir, tree, pu, tu, env)
  }
  let mut p = pu
  let mut t = tu
  if ir.strictness is @rule.Relaxed {
    p = relax_unwrap(ir.tree, p)
    t = relax_unwrap(tree, t)
    if ir.is_meta(p) {
      return bind_meta(ir, tree, p, tu, env)
    }
  }
  if ir.tree.kind_name(p) != tree.kind_name(t) {
    return false
  }
  match ir.raw.get(p) {
    Some(template) =>
      return match_raw_template(template, tree.node_text(t), env, budget)
    None => ()
  }
  let pc = pattern_children(ir, p)
  let tc = target_children(tree, t, ir.strictness)
  if pc.is_empty() && tc.is_empty() {
    if ir.strictness is @rule.Signature {
      return true
    }
    return text_eq_across(ir.tree, p, tree, t)
  }
  let memo : Map[(Int32, Int32, UInt64), Bool] = Map([])
  match_seq(ir, tree, pc, tc, 0, 0, env, budget, memo)
}

///|
/// Memoized trail-based sequence unifier.
fn match_seq(
  ir : PatternIr,
  tree : @cst.CstTree,
  pats : Array[PatElem],
  targets : Array[Int32],
  pi : Int32,
  ti : Int32,
  env : MetaEnv,
  budget : MatchBudget,
  memo : Map[(Int32, Int32, UInt64), Bool],
) -> Bool {
  if !budget.tick() {
    return false
  }
  let pn = pats.length()
  let tn = targets.length()
  if pi == pn {
    // Under Smart, leftover target anonymous tokens are redundant.
    if ti == tn {
      return true
    }
    let mut k = ti
    while k < tn {
      if tree.node(targets[k]).is_named() {
        return false
      }
      k = k + 1
    }
    return true
  }
  let sig = future_binding_sig(ir, pats, pi, env)
  let key = (pi, ti, sig)
  if memo.contains(key) {
    return false
  }
  let elem = pats[pi]
  match elem {
    MultiMeta(name, separator) => {
      let mut k = 0
      while ti + k <= tn {
        let cp = env.checkpoint()
        let captured : Array[Int32] = Array()
        let mut j = ti
        while j < ti + k {
          captured.push(targets[j])
          j = j + 1
        }
        let span = if captured.is_empty() {
          None
        } else {
          Some(
            @cst.ByteSpan::new(
              tree.node(captured[0]).start(),
              tree.node(captured[captured.length() - 1]).end(),
            ),
          )
        }
        match env.lookup(name) {
          Some(prev) => {
            let ok = match prev {
              Multi(nodes~, ..) =>
                nodes.length() == captured.length() &&
                ({
                  let mut eq = true
                  for q = 0; q < captured.length(); q = q + 1 {
                    if !structural_eq(tree, nodes[q], captured[q]) {
                      eq = false
                      break
                    }
                  }
                  eq
                })
              Single(_) | RawText(_) | RawMulti(_) => false
            }
            if ok &&
              match_seq(
                ir,
                tree,
                pats,
                targets,
                pi + 1,
                ti + k,
                env,
                budget,
                memo,
              ) {
              return true
            }
          }
          None => {
            env.bind(name, Multi(nodes=captured, span~, separator~))
            if match_seq(
                ir,
                tree,
                pats,
                targets,
                pi + 1,
                ti + k,
                env,
                budget,
                memo,
              ) {
              return true
            }
          }
        }
        env.rollback(cp)
        k = k + 1
      }
      memo.set(key, true)
      false
    }
    SingleMeta(_, _) | Node(_) => {
      let mut tpos = ti
      // Skip redundant target anonymous nodes when the pattern element is a
      // named node or a metavariable.
      let pattern_anon = match elem {
        Node(p) => !ir.tree.node(p).is_named()
        _ => false
      }
      if !pattern_anon {
        while tpos < tn && !tree.node(targets[tpos]).is_named() {
          tpos = tpos + 1
        }
      } else {
        // An explicit anonymous pattern token aligns with a target token of
        // the same kind; skip other redundant target punctuation first.
        let pk = match elem {
          Node(p) => ir.tree.kind_name(p)
          _ => ""
        }
        while tpos < tn &&
              !tree.node(targets[tpos]).is_named() &&
              tree.kind_name(targets[tpos]) != pk {
          tpos = tpos + 1
        }
      }
      if tpos >= tn {
        memo.set(key, true)
        return false
      }
      let cp = env.checkpoint()
      let matched = match elem {
        Node(p) => match_node(ir, tree, p, targets[tpos], env, budget)
        SingleMeta(p, _) => match_node(ir, tree, p, targets[tpos], env, budget)
        MultiMeta(_, _) => false
      }
      if matched &&
        match_seq(ir, tree, pats, targets, pi + 1, tpos + 1, env, budget, memo) {
        return true
      }
      env.rollback(cp)
      memo.set(key, true)
      false
    }
  }
}
