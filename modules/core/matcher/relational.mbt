///|
/// Compiled relation scan boundary.
pub(all) enum CompiledStopBy {
  CNeighbor
  CEnd
  CUntil(CompiledRuleNode)
}

///|
/// Compiled relation node.
pub(all) struct CompiledRelation {
  rule : CompiledRuleNode
  stop_by : CompiledStopBy
  field : String?
}

///|
/// Compiled rule algebra. Patterns are interned into `CompiledRule.patterns`.
pub(all) enum CompiledRuleNode {
  CPattern(Int32)
  CKind(String)
  CRegex(@string.Regex, String)
  CInside(CompiledRelation)
  CHas(CompiledRelation)
  CFollows(CompiledRelation)
  CPrecedes(CompiledRelation)
  CAll(Array[CompiledRuleNode])
  CAny(Array[CompiledRuleNode])
  CNot(CompiledRuleNode)
  CMatches(String)
}

///|
/// A rule ready for evaluation against any `CstTree`.
pub struct CompiledRule {
  config : @rule.RuleConfig
  rule : CompiledRuleNode
  utils : Map[String, CompiledRuleNode]
  patterns : Array[PatternIr]
  root_kinds : @rule.RootKindSet
  footprint : @rule.RelationFootprint
  required_kinds : Array[String]
  constraints : Map[String, CompiledRuleNode]
  unmatchable : Bool
}

///|
pub fn CompiledRule::id(self : CompiledRule) -> String {
  self.config.id
}

///|
pub fn CompiledRule::config(self : CompiledRule) -> @rule.RuleConfig {
  self.config
}

///|
pub fn CompiledRule::severity(self : CompiledRule) -> @rule.Severity {
  self.config.severity
}

///|
pub fn CompiledRule::message(self : CompiledRule) -> String {
  self.config.message
}

///|
pub fn CompiledRule::language(self : CompiledRule) -> @cst.LangId {
  self.config.language
}

///|
pub fn CompiledRule::root_kinds(self : CompiledRule) -> @rule.RootKindSet {
  self.root_kinds
}

///|
pub fn CompiledRule::footprint(self : CompiledRule) -> @rule.RelationFootprint {
  self.footprint
}

///|
pub fn CompiledRule::is_unmatchable(self : CompiledRule) -> Bool {
  self.unmatchable
}

///|
pub fn CompiledRule::patterns(self : CompiledRule) -> Array[PatternIr] {
  self.patterns.copy()
}

///|
priv struct CompileState {
  patterns : Array[PatternIr]
}

///|
fn[F : @cst.FrontendAdapter] compile_node(
  fe : F,
  state : CompileState,
  rule : @rule.RuleNode,
) -> CompiledRuleNode raise @rule.RuleError {
  match rule {
    @rule.Pattern(spec) => {
      let ir = compile_pattern(fe, spec) catch {
        e =>
          raise @rule.RuleError::InvalidRuleSchema(
            "pattern \"" + spec.code + "\": " + Show::to_string(e),
          )
      }
      let index = state.patterns.length().to_int()
      state.patterns.push(ir)
      CPattern(index)
    }
    @rule.Kind(name) => CKind(name)
    @rule.Regex(code) => {
      let re = @string.Regex::Regex(code) catch {
        e =>
          raise @rule.RuleError::InvalidRegex(code + ": " + Show::to_string(e))
      }
      CRegex(re, code)
    }
    @rule.Inside(spec) => CInside(compile_relation(fe, state, spec))
    @rule.Has(spec) => CHas(compile_relation(fe, state, spec))
    @rule.Follows(spec) => CFollows(compile_relation(fe, state, spec))
    @rule.Precedes(spec) => CPrecedes(compile_relation(fe, state, spec))
    @rule.All(nodes) => {
      let out : Array[CompiledRuleNode] = Array()
      for node in nodes {
        out.push(compile_node(fe, state, node))
      }
      CAll(out)
    }
    @rule.Any(nodes) => {
      let out : Array[CompiledRuleNode] = Array()
      for node in nodes {
        out.push(compile_node(fe, state, node))
      }
      CAny(out)
    }
    @rule.Not(node) => CNot(compile_node(fe, state, node))
    @rule.Matches(name) => CMatches(name)
  }
}

///|
fn[F : @cst.FrontendAdapter] compile_relation(
  fe : F,
  state : CompileState,
  spec : @rule.RelationSpec,
) -> CompiledRelation raise @rule.RuleError {
  let rule = compile_node(fe, state, spec.rule)
  let stop_by = match spec.stop_by {
    @rule.Neighbor => CNeighbor
    @rule.End => CEnd
    @rule.Until(boundary) => CUntil(compile_node(fe, state, boundary))
  }
  { rule, stop_by, field: spec.field, }
}

///|
fn compiled_root_kinds(
  node : CompiledRuleNode,
  patterns : Array[PatternIr],
  utils : Map[String, CompiledRuleNode],
  visiting : Map[String, Bool],
) -> @rule.RootKindSet {
  match node {
    CPattern(index) => {
      let ir = patterns[index.to_int()]
      match ir.root_kind() {
        Some(kind) => @rule.RootKindSet::Exact([kind])
        None => @rule.RootKindSet::Universe
      }
    }
    CKind(name) => @rule.RootKindSet::Exact([name])
    CMatches(name) =>
      match utils.get(name) {
        Some(sub) =>
          if visiting.contains(name) {
            @rule.RootKindSet::Universe
          } else {
            visiting.set(name, true)
            let result = compiled_root_kinds(sub, patterns, utils, visiting)
            let _ = visiting.remove(name)
            result
          }
        None => @rule.RootKindSet::Universe
      }
    CAll(nodes) => {
      let mut result = @rule.RootKindSet::Universe
      for child in nodes {
        result = result.intersection(
          compiled_root_kinds(child, patterns, utils, visiting),
        )
      }
      result
    }
    CAny(nodes) => {
      let mut result = @rule.RootKindSet::Exact([])
      for child in nodes {
        result = result.union(
          compiled_root_kinds(child, patterns, utils, visiting),
        )
      }
      result
    }
    _ => @rule.RootKindSet::Universe
  }
}

///|
fn collect_required_kinds(
  node : CompiledRuleNode,
  patterns : Array[PatternIr],
  utils : Map[String, CompiledRuleNode],
  visiting : Map[String, Bool],
  out : Array[String],
) -> Bool {
  // Returns true when pruning is impossible for some `Has`.
  match node {
    CHas(rel) => {
      let mut unbounded = collect_required_kinds(
        rel.rule,
        patterns,
        utils,
        visiting,
        out,
      )
      match rel.stop_by {
        CUntil(boundary) =>
          if collect_required_kinds(boundary, patterns, utils, visiting, out) {
            unbounded = true
          }
        _ => ()
      }
      match compiled_root_kinds(rel.rule, patterns, utils, Map([])) {
        @rule.RootKindSet::Exact(kinds) =>
          if kinds.is_empty() {
            unbounded = true
          } else {
            for kind in kinds {
              out.push(kind)
            }
          }
        @rule.RootKindSet::Universe => unbounded = true
      }
      unbounded
    }
    CInside(rel) | CFollows(rel) | CPrecedes(rel) =>
      collect_required_kinds(rel.rule, patterns, utils, visiting, out)
    CAll(nodes) | CAny(nodes) => {
      let mut unbounded = false
      for child in nodes {
        if collect_required_kinds(child, patterns, utils, visiting, out) {
          unbounded = true
        }
      }
      unbounded
    }
    CNot(child) => collect_required_kinds(child, patterns, utils, visiting, out)
    CMatches(name) =>
      match utils.get(name) {
        Some(sub) =>
          if visiting.contains(name) {
            false
          } else {
            visiting.set(name, true)
            let result = collect_required_kinds(
              sub, patterns, utils, visiting, out,
            )
            let _ = visiting.remove(name)
            result
          }
        None => true
      }
    _ => false
  }
}

///|
fn dedup_strings(names : Array[String]) -> Array[String] {
  let out : Array[String] = Array()
  for name in names {
    if !out.contains(name) {
      out.push(name)
    }
  }
  out
}

///|
/// Compile a rule config into an evaluable rule.
pub fn[F : @cst.FrontendAdapter] compile_rule(
  fe : F,
  cfg : @rule.RuleConfig,
) -> CompiledRule raise @rule.RuleError {
  let normalized = @rule.validate_rule(cfg)
  let state : CompileState = { patterns: [], }
  let rule = compile_node(fe, state, normalized.rule)
  let utils : Map[String, CompiledRuleNode] = Map([])
  for name, node in normalized.utils {
    utils.set(name, compile_node(fe, state, node))
  }
  let constraints : Map[String, CompiledRuleNode] = Map([])
  for name, node in normalized.constraints {
    constraints.set(name, compile_node(fe, state, node))
  }
  let patterns = state.patterns
  let root_kinds = compiled_root_kinds(rule, patterns, utils, Map([]))
  let raw_required : Array[String] = Array()
  let mut required = raw_required
  let unbounded = collect_required_kinds(
    rule,
    patterns,
    utils,
    Map([]),
    required,
  )
  if unbounded {
    required = []
  }
  {
    config: normalized,
    rule,
    utils,
    patterns,
    root_kinds,
    footprint: @rule.relation_footprint(normalized.rule, normalized.utils),
    required_kinds: dedup_strings(required),
    constraints,
    unmatchable: root_kinds.is_empty(),
  }
}

// ---------------------------------------------------------------------------
// Evaluator
// ---------------------------------------------------------------------------

///|
fn effective_prev(tree : @cst.CstTree, id : Int32) -> Int32? {
  let mut p = tree.node(id).prev_sibling_id()
  while p != @cst.NO_NODE {
    if !tree.node(p).is_trivia() {
      return Some(p)
    }
    p = tree.node(p).prev_sibling_id()
  }
  None
}

///|
fn effective_next(tree : @cst.CstTree, id : Int32) -> Int32? {
  let mut p = tree.node(id).next_sibling_id()
  while p != @cst.NO_NODE {
    if !tree.node(p).is_trivia() {
      return Some(p)
    }
    p = tree.node(p).next_sibling_id()
  }
  None
}

///|
fn kind_bloom_mask(tree : @cst.CstTree, kinds : Array[String]) -> UInt64 {
  let mut mask = 0UL
  for name in kinds {
    match tree.kind_id(name) {
      Some(id) => mask = mask | @cst.kind_bloom_bit(id)
      None => ()
    }
  }
  mask
}

///|
fn eval_all_from(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  nodes : Array[CompiledRuleNode],
  index : Int32,
  env : MetaEnv,
  budget : MatchBudget,
  cont : (MetaEnv) -> Bool,
) -> Bool {
  if index >= nodes.length() {
    return cont(env)
  }
  eval_rule_node(comp, tree, node, nodes[index], env, budget, fn(_) {
    eval_all_from(comp, tree, node, nodes, index + 1, env, budget, cont)
  })
}

///|
fn eval_standalone(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  rule : CompiledRuleNode,
  env : MetaEnv,
  budget : MatchBudget,
) -> Bool {
  eval_rule_node(comp, tree, node, rule, env, budget, fn(_) { true })
}

///|
fn field_ok(tree : @cst.CstTree, node : Int32, field : String?) -> Bool {
  match field {
    Some(name) => tree.field_name(node) == name
    None => true
  }
}

///|
fn eval_inside(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  rel : CompiledRelation,
  env : MetaEnv,
  budget : MatchBudget,
  cont : (MetaEnv) -> Bool,
) -> Bool {
  let mut edge = node
  let mut parent = tree.node(node).parent_id()
  while parent != @cst.NO_NODE {
    if !budget.tick() {
      return false
    }
    if field_ok(tree, edge, rel.field) {
      if eval_rule_node(comp, tree, parent, rel.rule, env, budget, cont) {
        return true
      }
    }
    match rel.stop_by {
      CNeighbor => break
      CEnd => ()
      CUntil(boundary) =>
        if eval_standalone(comp, tree, parent, boundary, env, budget) {
          return false
        }
    }
    edge = parent
    parent = tree.node(parent).parent_id()
  }
  false
}

///|
fn eval_has(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  rel : CompiledRelation,
  env : MetaEnv,
  budget : MatchBudget,
  cont : (MetaEnv) -> Bool,
) -> Bool {
  let mask = kind_bloom_mask(tree, comp.required_kinds)
  let end = tree.node(node).subtree_end
  match rel.stop_by {
    CNeighbor => {
      for child in tree.non_trivia_children(node) {
        if !field_ok(tree, child, rel.field) {
          continue
        }
        if eval_rule_node(comp, tree, child, rel.rule, env, budget, cont) {
          return true
        }
      }
      false
    }
    CEnd | CUntil(_) => {
      // Field constraints restrict the direct child branch.
      let branches : Array[Int32] = Array()
      for child in tree.non_trivia_children(node) {
        if field_ok(tree, child, rel.field) {
          branches.push(child)
        }
      }
      for branch in branches {
        let branch_end = tree.node(branch).subtree_end
        let mut idx = branch
        while idx < branch_end && idx < end {
          if !budget.tick() {
            return false
          }
          let cur = tree.node(idx)
          if mask != 0UL && (cur.subtree_mask() & mask) == 0UL {
            idx = cur.subtree_end()
            continue
          }
          if eval_rule_node(comp, tree, idx, rel.rule, env, budget, cont) {
            return true
          }
          match rel.stop_by {
            CUntil(boundary) =>
              if eval_standalone(comp, tree, idx, boundary, env, budget) {
                idx = cur.subtree_end()
                continue
              }
            _ => ()
          }
          idx = idx + 1
        }
      }
      false
    }
  }
}

///|
fn eval_sibling(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  rel : CompiledRelation,
  env : MetaEnv,
  budget : MatchBudget,
  cont : (MetaEnv) -> Bool,
  forward : Bool,
) -> Bool {
  let mut sib = if forward {
    effective_next(tree, node)
  } else {
    effective_prev(tree, node)
  }
  while sib is Some(id) {
    if !budget.tick() {
      return false
    }
    if field_ok(tree, id, rel.field) {
      if eval_rule_node(comp, tree, id, rel.rule, env, budget, cont) {
        return true
      }
    }
    match rel.stop_by {
      CNeighbor => return false
      CEnd => ()
      CUntil(boundary) =>
        if eval_standalone(comp, tree, id, boundary, env, budget) {
          return false
        }
    }
    sib = if forward {
      effective_next(tree, id)
    } else {
      effective_prev(tree, id)
    }
  }
  false
}

///|
/// Evaluate `rule` at `node`, invoking `cont` on success.
///
/// On failure the environment is always rolled back to its entry state.
pub fn eval_rule_node(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  rule : CompiledRuleNode,
  env : MetaEnv,
  budget : MatchBudget,
  cont : (MetaEnv) -> Bool,
) -> Bool {
  let cp = env.checkpoint()
  let result = eval_rule_inner(comp, tree, node, rule, env, budget, cont)
  if !result {
    env.rollback(cp)
  }
  result
}

///|
fn eval_rule_inner(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  rule : CompiledRuleNode,
  env : MetaEnv,
  budget : MatchBudget,
  cont : (MetaEnv) -> Bool,
) -> Bool {
  match rule {
    CPattern(index) => {
      let ir = comp.patterns[index.to_int()]
      if match_node(ir, tree, ir.root(), node, env, budget) {
        cont(env)
      } else {
        false
      }
    }
    CKind(name) => tree.kind_name(node) == name && cont(env)
    CRegex(re, _source) => {
      let text = tree.node_text(node)
      if text.length() > 65536 {
        false
      } else {
        match re.execute(text) {
          Some(_) => cont(env)
          None => false
        }
      }
    }
    CAll(nodes) => eval_all_from(comp, tree, node, nodes, 0, env, budget, cont)
    CAny(nodes) => {
      for child in nodes {
        if !budget.tick() {
          return false
        }
        let cp = env.checkpoint()
        if eval_rule_node(comp, tree, node, child, env, budget, cont) {
          return true
        }
        env.rollback(cp)
      }
      false
    }
    CNot(child) => {
      let cp = env.checkpoint()
      let matched = eval_standalone(comp, tree, node, child, env, budget)
      env.rollback(cp)
      if matched {
        false
      } else {
        cont(env)
      }
    }
    CMatches(name) =>
      match comp.utils.get(name) {
        Some(sub) => eval_rule_node(comp, tree, node, sub, env, budget, cont)
        None => false
      }
    CInside(rel) => eval_inside(comp, tree, node, rel, env, budget, cont)
    CHas(rel) => eval_has(comp, tree, node, rel, env, budget, cont)
    CFollows(rel) =>
      eval_sibling(comp, tree, node, rel, env, budget, cont, false)
    CPrecedes(rel) =>
      eval_sibling(comp, tree, node, rel, env, budget, cont, true)
  }
}

///|
/// Check a capture's post-filter constraints.
fn check_constraints(
  comp : CompiledRule,
  tree : @cst.CstTree,
  env : MetaEnv,
) -> Bool {
  for name, constraint in comp.constraints {
    match env.lookup(name) {
      Some(capture) => {
        let nodes = capture.nodes()
        for node in nodes {
          let budget = MatchBudget::new()
          let cp = env.checkpoint()
          let ok = eval_standalone(comp, tree, node, constraint, env, budget)
          env.rollback(cp)
          if !ok {
            return false
          }
        }
      }
      None => ()
    }
  }
  true
}

// ---------------------------------------------------------------------------
// Search
// ---------------------------------------------------------------------------

///|
/// One successful rule match.
pub(all) struct RuleMatch {
  rule_id : String
  severity : @rule.Severity
  message : String
  node : Int32
  span : @cst.ByteSpan
  captures : Map[String, Capture]
}

///|
pub fn RuleMatch::capture(self : RuleMatch, name : String) -> Capture? {
  self.captures.get(name)
}

///|
pub fn RuleMatch::text(self : RuleMatch, tree : @cst.CstTree) -> String {
  tree.node_text(self.node)
}

///|
fn candidate_nodes_for_rule(
  tree : @cst.CstTree,
  rule : CompiledRule,
) -> Array[Int32] {
  match rule.root_kinds {
    @rule.RootKindSet::Universe => {
      let out : Array[Int32] = Array()
      let n = tree.node_count()
      let mut i : Int32 = 0
      while i < n {
        out.push(i)
        i = i + 1
      }
      out
    }
    @rule.RootKindSet::Exact(kinds) => {
      let seen : Map[Int32, Bool] = Map([])
      let out : Array[Int32] = Array()
      for kind in kinds {
        match tree.kind_id(kind) {
          Some(kind_id) =>
            for id in tree.nodes_of_kind(kind_id) {
              if !seen.contains(id) {
                seen.set(id, true)
                out.push(id)
              }
            }
          None => ()
        }
      }
      out.sort()
      out
    }
  }
}

///|
fn run_rule_at(
  comp : CompiledRule,
  tree : @cst.CstTree,
  node : Int32,
  budget_steps : Int32,
) -> RuleMatch? {
  let env = MetaEnv::new()
  let budget = MatchBudget::new(steps=budget_steps)
  let ok = eval_rule_node(comp, tree, node, comp.rule, env, budget, fn(_) {
    true
  })
  if !ok || !check_constraints(comp, tree, env) {
    return None
  }
  Some({
    rule_id: comp.config.id,
    severity: comp.config.severity,
    message: comp.config.message,
    node,
    span: tree.node(node).span(),
    captures: env.snapshot(),
  })
}

///|
/// Match every rule against all statically possible root nodes.
pub fn match_all_rules(
  tree : @cst.CstTree,
  rules : Array[CompiledRule],
  budget_steps~ : Int32 = 10_000,
) -> Array[RuleMatch] {
  let out : Array[RuleMatch] = Array()
  for rule in rules {
    if rule.unmatchable {
      continue
    }
    for node in candidate_nodes_for_rule(tree, rule) {
      match run_rule_at(rule, tree, node, budget_steps) {
        Some(m) => out.push(m)
        None => ()
      }
    }
  }
  out
}

///|
/// Differential-testing helper: evaluates every rule at every node.
pub fn search_bruteforce(
  tree : @cst.CstTree,
  rules : Array[CompiledRule],
  budget_steps~ : Int32 = 10_000,
) -> Array[RuleMatch] {
  let out : Array[RuleMatch] = Array()
  let n = tree.node_count()
  for rule in rules {
    if rule.unmatchable {
      continue
    }
    let mut i : Int32 = 0
    while i < n {
      match run_rule_at(rule, tree, i, budget_steps) {
        Some(m) => out.push(m)
        None => ()
      }
      i = i + 1
    }
  }
  out
}
