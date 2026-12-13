///|
/// Diagnostic severity attached to a rule (aligned with SARIF levels).
#derive(Eq, @debug.Debug)
pub(all) enum Severity {
  Error
  Warning
  Info
  Hint
  Off
}

///|
pub fn Severity::from_name(name : StringView) -> Severity? {
  match name.to_lower() {
    "error" => Some(Error)
    "warning" | "warn" => Some(Warning)
    "info" => Some(Info)
    "hint" => Some(Hint)
    "off" => Some(Off)
    _ => None
  }
}

///|
pub fn Severity::name(self : Severity) -> String {
  match self {
    Error => "error"
    Warning => "warning"
    Info => "info"
    Hint => "hint"
    Off => "off"
  }
}

///|
pub impl Show for Severity with fn output(self, logger) {
  logger.write_string(self.name())
}

///|
/// Five-level pattern matching strictness, matching ast-grep semantics.
#derive(Eq, @debug.Debug)
pub(all) enum MatchStrictness {
  /// Every node including anonymous punctuation and trivia must match.
  Cst
  /// Default: skip trivia on both sides, ignore redundant target anon nodes.
  Smart
  /// Only named AST nodes (no trivia, no punctuation).
  Ast
  /// `Ast` plus transparent single-child wrapper unwrapping.
  Relaxed
  /// `Ast` but leaf identifier / literal text is ignored.
  Signature
}

///|
pub fn MatchStrictness::from_name(name : StringView) -> MatchStrictness? {
  match name.to_lower() {
    "cst" => Some(Cst)
    "smart" | "default" => Some(Smart)
    "ast" => Some(Ast)
    "relaxed" => Some(Relaxed)
    "signature" | "sig" => Some(Signature)
    _ => None
  }
}

///|
pub fn MatchStrictness::name(self : MatchStrictness) -> String {
  match self {
    Cst => "cst"
    Smart => "smart"
    Ast => "ast"
    Relaxed => "relaxed"
    Signature => "signature"
  }
}

///|
pub impl Show for MatchStrictness with fn output(self, logger) {
  logger.write_string(self.name())
}

///|
/// A pattern fragment plus the context needed to disambiguate its parse.
#derive(Eq, @debug.Debug)
pub(all) struct PatternSpec {
  code : String
  context : String?
  selector : String?
  strictness : MatchStrictness
  expando_char : Char?
}

///|
pub fn PatternSpec::new(
  code : String,
  context? : String,
  selector? : String,
  strictness~ : MatchStrictness = MatchStrictness::Smart,
  expando_char? : Char,
) -> PatternSpec {
  { code, context, selector, strictness, expando_char, }
}

///|
pub fn PatternSpec::simple(code : String) -> PatternSpec {
  {
    code,
    context: None,
    selector: None,
    strictness: Smart,
    expando_char: None,
  }
}

///|
/// Relation scan boundary.
#derive(Eq, @debug.Debug)
pub(all) enum StopBy {
  /// Immediate neighbour only (parent / direct child / adjacent sibling).
  Neighbor
  /// Unbounded: root, all descendants, or all left/right siblings.
  End
  /// Stop when a boundary node matches the given rule.
  Until(RuleNode)
}

///|
/// One relational operator with its scan boundary and optional field filter.
#derive(Eq, @debug.Debug)
pub(all) struct RelationSpec {
  rule : RuleNode
  stop_by : StopBy
  field : String?
}

///|
/// The rule algebra: atomic, relational and composite nodes.
#derive(Eq, @debug.Debug)
pub(all) enum RuleNode {
  // Atomic
  Pattern(PatternSpec)
  Kind(String)
  Regex(String)
  // Relational
  Inside(RelationSpec)
  Has(RelationSpec)
  Follows(RelationSpec)
  Precedes(RelationSpec)
  // Composite
  All(Array[RuleNode])
  Any(Array[RuleNode])
  Not(RuleNode)
  Matches(String)
}

///|
pub fn RuleNode::pattern(code : String) -> RuleNode {
  Pattern(PatternSpec::simple(code))
}

///|
pub fn RuleNode::kind(name : String) -> RuleNode {
  Kind(name)
}

///|
pub fn RuleNode::all(nodes : Array[RuleNode]) -> RuleNode {
  All(nodes)
}

///|
pub fn RuleNode::any(nodes : Array[RuleNode]) -> RuleNode {
  Any(nodes)
}

///|
pub fn RuleNode::not(node : RuleNode) -> RuleNode {
  Not(node)
}

///|
pub fn RuleNode::inside(
  node : RuleNode,
  stop_by~ : StopBy = Neighbor,
) -> RuleNode {
  Inside({ rule: node, stop_by, field: None, })
}

///|
pub fn RuleNode::has(node : RuleNode, stop_by~ : StopBy = Neighbor) -> RuleNode {
  Has({ rule: node, stop_by, field: None, })
}

///|
pub fn RuleNode::follows(
  node : RuleNode,
  stop_by~ : StopBy = Neighbor,
) -> RuleNode {
  Follows({ rule: node, stop_by, field: None, })
}

///|
pub fn RuleNode::precedes(
  node : RuleNode,
  stop_by~ : StopBy = Neighbor,
) -> RuleNode {
  Precedes({ rule: node, stop_by, field: None, })
}

///|
/// v0.1 frozen metavariable transform pipeline.
#derive(Eq, @debug.Debug)
pub(all) enum TransformOp {
  /// Substring by UTF-8 character index (negative counts from the end).
  Substring(source~ : String, start_char~ : Int32?, end_char~ : Int32?)
  /// Regex replacement using `@string.Regex` (supports `$1` / `$name`).
  Replace(source~ : String, regex~ : String, by~ : String, replace_all~ : Bool)
}

///|
/// Per-rule fixpoint policy.
#derive(Eq, @debug.Debug)
pub(all) struct FixpointPolicy {
  enabled : Bool?
  max_iterations : Int32?
  max_growth_ratio : Double?
  enforce_syntax_guard : Bool?
  enable_incremental : Bool?
}

///|
pub fn FixpointPolicy::default() -> FixpointPolicy {
  {
    enabled: None,
    max_iterations: None,
    max_growth_ratio: None,
    enforce_syntax_guard: None,
    enable_incremental: None,
  }
}

///|
/// A frozen v0.1 rule configuration.
pub(all) struct RuleConfig {
  id : String
  language : @cst.LangId
  severity : Severity
  message : String
  note : String?
  url : String?
  files : Array[String]
  ignores : Array[String]
  utils : Map[String, RuleNode]
  rule : RuleNode
  constraints : Map[String, RuleNode]
  transform : Map[String, TransformOp]
  fix : String?
  fixpoint : FixpointPolicy?
}

///|
pub fn RuleConfig::new(
  id : String,
  language : @cst.LangId,
  rule : RuleNode,
) -> RuleConfig {
  {
    id,
    language,
    severity: Warning,
    message: "",
    note: None,
    url: None,
    files: [],
    ignores: [],
    utils: Map([]),
    rule,
    constraints: Map([]),
    transform: Map([]),
    fix: None,
    fixpoint: None,
  }
}

///|
/// Rule decoding / validation failures.
#derive(@debug.Debug)
pub(all) suberror RuleError {
  InvalidRuleSchema(String)
  UnknownUtilRule(String)
  CyclicUtilDependency(Array[String])
  UnsupportedInV01(String)
  InvalidRegex(String)
}

///|
pub impl Show for RuleError with fn output(self, logger) {
  match self {
    InvalidRuleSchema(detail) =>
      logger.write_string("invalid rule schema: " + detail)
    UnknownUtilRule(name) => logger.write_string("unknown util rule: " + name)
    CyclicUtilDependency(path) =>
      logger.write_string("cyclic util dependency: " + path.join(" -> "))
    UnsupportedInV01(field) =>
      logger.write_string("field \"" + field + "\" is reserved for v0.2")
    InvalidRegex(detail) => logger.write_string("invalid regex: " + detail)
  }
}
