///|
/// Collect every `Matches(name)` reference in a rule tree (including relation
/// boundaries), appending names to `out`.
fn collect_matches(rule : RuleNode, out : Array[String]) -> Unit {
  match rule {
    Matches(name) => out.push(name)
    All(nodes) | Any(nodes) =>
      for node in nodes {
        collect_matches(node, out)
      }
    Not(node) => collect_matches(node, out)
    Inside(spec) | Has(spec) | Follows(spec) | Precedes(spec) => {
      collect_matches(spec.rule, out)
      match spec.stop_by {
        Until(boundary) => collect_matches(boundary, out)
        _ => ()
      }
    }
    _ => ()
  }
}

///|
/// Color constants for three-colour DFS.
const WHITE : Int32 = 0

///|
const GRAY : Int32 = 1

///|
const BLACK : Int32 = 2

///|
fn dfs_util(
  name : String,
  utils : Map[String, RuleNode],
  color : Map[String, Int32],
  stack : Array[String],
) -> Unit raise RuleError {
  color.set(name, GRAY)
  stack.push(name)
  let node = match utils.get(name) {
    Some(n) => n
    None => raise RuleError::UnknownUtilRule(name)
  }
  let refs : Array[String] = Array()
  collect_matches(node, refs)
  for ref_name in refs {
    if !utils.contains(ref_name) {
      raise RuleError::UnknownUtilRule(ref_name)
    }
    match color.get(ref_name) {
      Some(GRAY) => {
        // Reconstruct the cycle path from the DFS stack.
        let start = stack.search_by(fn(n) { n == ref_name }).unwrap_or(0)
        let path : Array[String] = Array()
        for i = start; i < stack.length(); i = i + 1 {
          path.push(stack[i])
        }
        path.push(ref_name)
        raise RuleError::CyclicUtilDependency(path)
      }
      Some(BLACK) => ()
      _ => dfs_util(ref_name, utils, color, stack)
    }
  }
  let _ = stack.pop()
  color.set(name, BLACK)
}

///|
/// Pass 1a: verify every `utils` reference exists and the graph is acyclic.
pub fn validate_utils(
  utils : Map[String, RuleNode],
  root : RuleNode,
) -> Unit raise RuleError {
  let refs : Array[String] = Array()
  collect_matches(root, refs)
  for name in refs {
    if !utils.contains(name) {
      raise RuleError::UnknownUtilRule(name)
    }
  }
  let color : Map[String, Int32] = Map([])
  for name in utils.keys() {
    color.set(name, WHITE)
  }
  for name in utils.keys() {
    if color.get(name) == Some(WHITE) {
      let stack : Array[String] = Array()
      dfs_util(name, utils, color, stack)
    }
  }
}

///|
/// Names referenced by a transform's `source` field (a leading `$` is
/// ignored).
fn transform_source(op : TransformOp) -> String {
  let raw = match op {
    Substring(source~, ..) => source
    Replace(source~, ..) => source
  }
  if raw.has_prefix("$") {
    raw[1:].to_owned()
  } else {
    raw
  }
}

///|
fn transform_refs(name : String, op : TransformOp) -> Bool {
  transform_source(op) == name
}

///|
/// Pass 1b: transform dependency cycles (`a` derived from `b`, `b` from `a`).
pub fn validate_transforms(
  transform : Map[String, TransformOp],
) -> Unit raise RuleError {
  let color : Map[String, Int32] = Map([])
  for name in transform.keys() {
    color.set(name, WHITE)
  }
  let names : Array[String] = Array()
  for name in transform.keys() {
    names.push(name)
  }
  for root_name in names {
    if color.get(root_name) != Some(WHITE) {
      continue
    }
    // Iterative DFS with an explicit path, so long chains stay stack-safe.
    let path : Array[String] = Array()
    let stack : Array[String] = Array()
    stack.push(root_name)
    while !stack.is_empty() {
      let name = stack[stack.length() - 1]
      if color.get(name) == Some(WHITE) {
        color.set(name, GRAY)
        path.push(name)
        let op = transform[name]
        let src = transform_source(op)
        if transform.contains(src) {
          match color.get(src) {
            Some(GRAY) => {
              let start = path.search_by(fn(n) { n == src }).unwrap_or(0)
              let cycle : Array[String] = Array()
              for i = start; i < path.length(); i = i + 1 {
                cycle.push(path[i])
              }
              cycle.push(src)
              raise RuleError::InvalidRuleSchema(
                "cyclic transform dependency: " + cycle.join(" -> "),
              )
            }
            Some(BLACK) => ()
            _ => stack.push(src)
          }
        }
      } else if color.get(name) == Some(GRAY) {
        let _ = stack.pop()
        let _ = path.pop()
        color.set(name, BLACK)
      } else {
        let _ = stack.pop()
      }
    }
    let _ = transform_refs(root_name, transform[root_name])
  }
}

///|
/// Pass 2 bucket for `All` child ordering.
fn rule_bucket(rule : RuleNode) -> Int32 {
  match rule {
    Kind(_) => 0
    Pattern(_) | Matches(_) => 1
    Regex(_) => 2
    Inside(_) | Has(_) | Follows(_) | Precedes(_) => 3
    Not(_) => 4
    All(_) | Any(_) => 1
  }
}

///|
fn reorder_relation(spec : RelationSpec) -> RelationSpec {
  let stop_by = match spec.stop_by {
    Until(boundary) => Until(reorder_rule(boundary))
    other => other
  }
  { rule: reorder_rule(spec.rule), stop_by, field: spec.field, }
}

///|
/// Recursively apply positive-first stable bucketing to every `All`.
pub fn reorder_rule(rule : RuleNode) -> RuleNode {
  match rule {
    All(nodes) => {
      let buckets : Array[Array[RuleNode]] = [[], [], [], [], []]
      for node in nodes {
        let normalized = reorder_rule(node)
        buckets[rule_bucket(normalized)].push(normalized)
      }
      let out : Array[RuleNode] = Array()
      for bucket in buckets {
        for node in bucket {
          out.push(node)
        }
      }
      All(out)
    }
    Any(nodes) => {
      let out : Array[RuleNode] = Array()
      for node in nodes {
        out.push(reorder_rule(node))
      }
      Any(out)
    }
    Not(node) => Not(reorder_rule(node))
    Inside(spec) => Inside(reorder_relation(spec))
    Has(spec) => Has(reorder_relation(spec))
    Follows(spec) => Follows(reorder_relation(spec))
    Precedes(spec) => Precedes(reorder_relation(spec))
    other => other
  }
}

///|
/// Run all compile-time validators and return a normalized configuration.
pub fn validate_rule(cfg : RuleConfig) -> RuleConfig raise RuleError {
  validate_utils(cfg.utils, cfg.rule)
  validate_transforms(cfg.transform)
  // Constraints may themselves reference utils.
  for _name, constraint in cfg.constraints {
    validate_utils(cfg.utils, constraint)
  }
  let rule = reorder_rule(cfg.rule)
  let utils : Map[String, RuleNode] = Map([])
  for k, v in cfg.utils {
    utils.set(k, reorder_rule(v))
  }
  let constraints : Map[String, RuleNode] = Map([])
  for k, v in cfg.constraints {
    constraints.set(k, reorder_rule(v))
  }
  { ..cfg, rule, utils, constraints, }
}
