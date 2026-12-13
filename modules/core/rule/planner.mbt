///|
/// Abstract set of possible root kind names for a rule.
#derive(Eq, @debug.Debug)
pub(all) enum RootKindSet {
  /// The rule can only match nodes whose kind name is in this list.
  Exact(Array[String])
  /// No static bound (e.g. a root metavariable pattern).
  Universe
}

///|
pub fn RootKindSet::is_universe(self : RootKindSet) -> Bool {
  match self {
    Universe => true
    Exact(_) => false
  }
}

///|
/// True for `Exact([])`: the rule can never match anything.
pub fn RootKindSet::is_empty(self : RootKindSet) -> Bool {
  match self {
    Exact(names) => names.is_empty()
    Universe => false
  }
}

///|
pub fn RootKindSet::names(self : RootKindSet) -> Array[String] {
  match self {
    Exact(names) => names.copy()
    Universe => []
  }
}

///|
fn dedup_sorted(names : Array[String]) -> Array[String] {
  let sorted = names.copy()
  sorted.sort()
  let out : Array[String] = Array()
  for name in sorted {
    match out.last() {
      Some(prev) => if prev != name { out.push(name) }
      None => out.push(name)
    }
  }
  out
}

///|
fn intersect_names(a : Array[String], b : Array[String]) -> Array[String] {
  let out : Array[String] = Array()
  for name in a {
    if b.contains(name) {
      out.push(name)
    }
  }
  dedup_sorted(out)
}

///|
pub fn RootKindSet::intersection(
  self : RootKindSet,
  other : RootKindSet,
) -> RootKindSet {
  match (self, other) {
    (Universe, x) => x
    (x, Universe) => x
    (Exact(a), Exact(b)) => Exact(intersect_names(a, b))
  }
}

///|
pub fn RootKindSet::union(
  self : RootKindSet,
  other : RootKindSet,
) -> RootKindSet {
  match (self, other) {
    (Universe, _) | (_, Universe) => Universe
    (Exact(a), Exact(b)) => {
      let combined = a.copy()
      for name in b {
        combined.push(name)
      }
      Exact(dedup_sorted(combined))
    }
  }
}

///|
/// Resolver for the compiled root kind of a pattern. `None` means the pattern
/// is rooted at a metavariable, hence unconstrained.
pub type PatternRootResolver = (PatternSpec) -> String?

///|
fn analyze_root_kinds_inner(
  rule : RuleNode,
  utils : Map[String, RuleNode],
  pattern_root : PatternRootResolver,
  visiting : Map[String, Bool],
) -> RootKindSet {
  match rule {
    Kind(name) => Exact([name])
    Pattern(spec) =>
      match pattern_root(spec) {
        Some(name) => Exact([name])
        None => Universe
      }
    Regex(_) => Universe
    Inside(_) | Has(_) | Follows(_) | Precedes(_) | Not(_) => Universe
    Matches(name) =>
      match utils.get(name) {
        Some(sub) =>
          if visiting.contains(name) {
            Universe
          } else {
            visiting.set(name, true)
            let result = analyze_root_kinds_inner(
              sub, utils, pattern_root, visiting,
            )
            let _ = visiting.remove(name)
            result
          }
        None => Universe
      }
    All(nodes) => {
      let mut result = Universe
      for node in nodes {
        result = result.intersection(
          analyze_root_kinds_inner(node, utils, pattern_root, visiting),
        )
      }
      result
    }
    Any(nodes) => {
      let mut result = Exact([])
      for node in nodes {
        result = result.union(
          analyze_root_kinds_inner(node, utils, pattern_root, visiting),
        )
      }
      result
    }
  }
}

///|
/// Pass 3 abstract interpretation of a rule's possible root kinds.
pub fn analyze_root_kinds(
  rule : RuleNode,
  utils : Map[String, RuleNode],
  pattern_root : PatternRootResolver,
) -> RootKindSet {
  analyze_root_kinds_inner(rule, utils, pattern_root, Map([]))
}

///|
/// True when the static analysis proves the rule can never match.
pub fn is_statically_unmatchable(
  rule : RuleNode,
  utils : Map[String, RuleNode],
  pattern_root : PatternRootResolver,
) -> Bool {
  analyze_root_kinds(rule, utils, pattern_root).is_empty()
}

///|
fn collect_has_roots(
  rule : RuleNode,
  utils : Map[String, RuleNode],
  pattern_root : PatternRootResolver,
  visiting : Map[String, Bool],
  out : Array[String],
) -> Bool {
  // Returns `true` when some sub-rule is unbounded (Universe).
  match rule {
    Inside(spec) | Has(spec) | Follows(spec) | Precedes(spec) => {
      let mut unbounded = collect_has_roots(
        spec.rule,
        utils,
        pattern_root,
        visiting,
        out,
      )
      match spec.stop_by {
        Until(boundary) =>
          if collect_has_roots(boundary, utils, pattern_root, visiting, out) {
            unbounded = true
          }
        _ => ()
      }
      if rule is Has(_) {
        match
          analyze_root_kinds_inner(spec.rule, utils, pattern_root, Map([])) {
          Exact(names) =>
            if names.is_empty() {
              unbounded = true
            } else {
              for name in names {
                out.push(name)
              }
            }
          Universe => unbounded = true
        }
      }
      unbounded
    }
    All(nodes) | Any(nodes) => {
      let mut unbounded = false
      for node in nodes {
        if collect_has_roots(node, utils, pattern_root, visiting, out) {
          unbounded = true
        }
      }
      unbounded
    }
    Not(node) => collect_has_roots(node, utils, pattern_root, visiting, out)
    Matches(name) =>
      match utils.get(name) {
        Some(sub) =>
          if visiting.contains(name) {
            false
          } else {
            visiting.set(name, true)
            let result = collect_has_roots(
              sub, utils, pattern_root, visiting, out,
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
/// Kinds that must be present in a subtree for a `Has` relation to have any
/// chance. An empty list means "no pruning possible" (unbounded).
pub fn required_descendant_kinds(
  rule : RuleNode,
  utils : Map[String, RuleNode],
  pattern_root : PatternRootResolver,
) -> Array[String] {
  let out : Array[String] = Array()
  let unbounded = collect_has_roots(rule, utils, pattern_root, Map([]), out)
  if unbounded {
    []
  } else {
    dedup_sorted(out)
  }
}

///|
/// Static relation footprint used by dirty-range incremental matching.
#derive(Eq, @debug.Debug)
pub(all) struct RelationFootprint {
  mut uses_inside : Bool
  mut uses_has : Bool
  mut uses_sibling : Bool
  mut sibling_unbounded : Bool
}

///|
pub fn RelationFootprint::none() -> RelationFootprint {
  {
    uses_inside: false,
    uses_has: false,
    uses_sibling: false,
    sibling_unbounded: false,
  }
}

///|
fn footprint_inner(
  rule : RuleNode,
  utils : Map[String, RuleNode],
  visiting : Map[String, Bool],
  fp : RelationFootprint,
) -> Unit {
  match rule {
    Inside(spec) => {
      fp.uses_inside = true
      footprint_inner(spec.rule, utils, visiting, fp)
      match spec.stop_by {
        Until(boundary) => footprint_inner(boundary, utils, visiting, fp)
        _ => ()
      }
    }
    Has(spec) => {
      fp.uses_has = true
      footprint_inner(spec.rule, utils, visiting, fp)
      match spec.stop_by {
        Until(boundary) => footprint_inner(boundary, utils, visiting, fp)
        _ => ()
      }
    }
    Follows(spec) | Precedes(spec) => {
      fp.uses_sibling = true
      match spec.stop_by {
        Neighbor => ()
        End | Until(_) => fp.sibling_unbounded = true
      }
      footprint_inner(spec.rule, utils, visiting, fp)
      match spec.stop_by {
        Until(boundary) => footprint_inner(boundary, utils, visiting, fp)
        _ => ()
      }
    }
    All(nodes) | Any(nodes) =>
      for node in nodes {
        footprint_inner(node, utils, visiting, fp)
      }
    Not(node) => footprint_inner(node, utils, visiting, fp)
    Matches(name) =>
      match utils.get(name) {
        Some(sub) =>
          if !visiting.contains(name) {
            visiting.set(name, true)
            footprint_inner(sub, utils, visiting, fp)
            let _ = visiting.remove(name)
          }
        None => ()
      }
    _ => ()
  }
}

///|
/// Pass 4: derive the static relation footprint of a rule.
pub fn relation_footprint(
  rule : RuleNode,
  utils : Map[String, RuleNode],
) -> RelationFootprint {
  let fp = RelationFootprint::none()
  footprint_inner(rule, utils, Map([]), fp)
  fp
}

///|
/// Bloom mask of the kinds required by `Has` sub-rules, given a mapping from
/// kind name to its interned id in the target tree.
pub fn subtree_bloom_mask(
  kinds : Array[String],
  kind_id_of : (String) -> Int32?,
) -> UInt64 {
  let mut mask = 0UL
  for name in kinds {
    match kind_id_of(name) {
      Some(id) => mask = mask | @cst.kind_bloom_bit(id)
      None => ()
    }
  }
  mask
}
