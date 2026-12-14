///|
/// Small helpers shared by the JSON / YAML rule codecs.
fn schema_error(detail : String) -> RuleError {
  RuleError::InvalidRuleSchema(detail)
}

///|
fn expect_object(
  json : @json.Json,
  ctx : String,
) -> Map[String, @json.Json] raise RuleError {
  match json {
    Object(obj) => obj
    _ => raise schema_error(ctx + ": expected an object")
  }
}

///|
fn expect_string(json : @json.Json, ctx : String) -> String raise RuleError {
  match json {
    String(s) => s
    _ => raise schema_error(ctx + ": expected a string")
  }
}

///|
fn expect_array(
  json : @json.Json,
  ctx : String,
) -> Array[@json.Json] raise RuleError {
  match json {
    Array(arr) => arr
    _ => raise schema_error(ctx + ": expected an array")
  }
}

///|
fn expect_bool(json : @json.Json, ctx : String) -> Bool raise RuleError {
  match json {
    True => true
    False => false
    _ => raise schema_error(ctx + ": expected a boolean")
  }
}

///|
fn expect_int(json : @json.Json, ctx : String) -> Int32 raise RuleError {
  match json {
    Number(n, ..) => n.to_int()
    _ => raise schema_error(ctx + ": expected a number")
  }
}

///|
fn expect_string_array(
  json : @json.Json,
  ctx : String,
) -> Array[String] raise RuleError {
  let arr = expect_array(json, ctx)
  let out : Array[String] = Array()
  for i = 0; i < arr.length(); i = i + 1 {
    out.push(expect_string(arr[i], ctx + "[" + i.to_string() + "]"))
  }
  out
}

///|
fn obj_get_any(
  obj : Map[String, @json.Json],
  names : Array[String],
) -> @json.Json? {
  for name in names {
    match obj.get(name) {
      Some(v) => return Some(v)
      None => ()
    }
  }
  None
}

///|
fn unsupported_if_present(
  obj : Map[String, @json.Json],
  names : Array[String],
  canonical : String,
) -> Unit raise RuleError {
  for name in names {
    if obj.contains(name) {
      raise RuleError::UnsupportedInV01(canonical)
    }
  }
}

///|
fn check_keys(
  obj : Map[String, @json.Json],
  allowed : Array[String],
  ctx : String,
) -> Unit raise RuleError {
  for key in obj.keys() {
    let mut ok = false
    for a in allowed {
      if key == a {
        ok = true
        break
      }
    }
    if !ok {
      raise schema_error(ctx + ": unknown field \"" + key + "\"")
    }
  }
}

///|
fn decode_strictness(
  value : @json.Json,
  ctx : String,
) -> MatchStrictness raise RuleError {
  let name = expect_string(value, ctx)
  match MatchStrictness::from_name(name) {
    Some(s) => s
    None => raise schema_error(ctx + ": unknown strictness \"" + name + "\"")
  }
}

///|
fn decode_pattern_spec(json : @json.Json) -> PatternSpec raise RuleError {
  match json {
    String(code) => PatternSpec::simple(code)
    Object(obj) => {
      check_keys(
        obj,
        [
          "code", "context", "selector", "strictness", "expandoChar", "expando_char",
        ],
        "pattern",
      )
      let code = match obj.get("code") {
        Some(v) => expect_string(v, "pattern.code")
        None => raise schema_error("pattern: missing required field \"code\"")
      }
      let context = match obj.get("context") {
        Some(v) => Some(expect_string(v, "pattern.context"))
        None => None
      }
      let selector = match obj.get("selector") {
        Some(v) => Some(expect_string(v, "pattern.selector"))
        None => None
      }
      let strictness = match obj.get("strictness") {
        Some(v) => decode_strictness(v, "pattern.strictness")
        None => MatchStrictness::Smart
      }
      let expando_char = match
        obj_get_any(obj, ["expandoChar", "expando_char"]) {
        Some(v) => {
          let s = expect_string(v, "pattern.expandoChar")
          let chars = s.to_array()
          if chars.length() != 1 {
            raise schema_error(
              "pattern.expandoChar: expected a single character",
            )
          }
          Some(chars[0])
        }
        None => None
      }
      { code, context, selector, strictness, expando_char, }
    }
    _ => raise schema_error("pattern: expected a string or an object")
  }
}

///|
fn decode_stop_by(obj : Map[String, @json.Json]) -> StopBy raise RuleError {
  match obj_get_any(obj, ["stopBy", "stop_by"]) {
    Some(v) =>
      match v {
        String(name) =>
          match name.to_lower() {
            "neighbor" => Neighbor
            "end" => End
            _ => raise schema_error("stopBy: unknown value \"" + name + "\"")
          }
        _ => Until(decode_rule(v))
      }
    None => Neighbor
  }
}

///|
fn decode_relation(
  obj : Map[String, @json.Json],
) -> RelationSpec raise RuleError {
  let rule = decode_rule_object(obj)
  let stop_by = decode_stop_by(obj)
  let field = match obj.get("field") {
    Some(v) => Some(expect_string(v, "relation.field"))
    None => None
  }
  { rule, stop_by, field, }
}

///|
fn decode_transform(
  json : @json.Json,
  ctx : String,
) -> TransformOp raise RuleError {
  let obj = expect_object(json, ctx)
  unsupported_if_present(obj, ["convert"], "transform.convert")
  unsupported_if_present(obj, ["rewrite"], "transform.rewrite")
  if obj.contains("substring") {
    check_keys(obj, ["substring"], ctx)
    let sub = expect_object(obj["substring"], ctx + ".substring")
    check_keys(
      sub,
      ["source", "startChar", "endChar", "start_char", "end_char"],
      ctx + ".substring",
    )
    let source = match sub.get("source") {
      Some(v) => expect_string(v, ctx + ".substring.source")
      None => raise schema_error(ctx + ".substring: missing \"source\"")
    }
    let start_char = match obj_get_any(sub, ["startChar", "start_char"]) {
      Some(v) => Some(expect_int(v, ctx + ".substring.startChar"))
      None => None
    }
    let end_char = match obj_get_any(sub, ["endChar", "end_char"]) {
      Some(v) => Some(expect_int(v, ctx + ".substring.endChar"))
      None => None
    }
    Substring(source~, start_char~, end_char~)
  } else if obj.contains("replace") {
    check_keys(obj, ["replace"], ctx)
    let rep = expect_object(obj["replace"], ctx + ".replace")
    check_keys(
      rep,
      ["source", "regex", "by", "replaceAll", "replace_all"],
      ctx + ".replace",
    )
    let source = match rep.get("source") {
      Some(v) => expect_string(v, ctx + ".replace.source")
      None => raise schema_error(ctx + ".replace: missing \"source\"")
    }
    let regex = match rep.get("regex") {
      Some(v) => expect_string(v, ctx + ".replace.regex")
      None => raise schema_error(ctx + ".replace: missing \"regex\"")
    }
    let by = match rep.get("by") {
      Some(v) => expect_string(v, ctx + ".replace.by")
      None => raise schema_error(ctx + ".replace: missing \"by\"")
    }
    let replace_all = match obj_get_any(rep, ["replaceAll", "replace_all"]) {
      Some(v) => expect_bool(v, ctx + ".replace.replaceAll")
      None => false
    }
    Replace(source~, regex~, by~, replace_all~)
  } else {
    raise schema_error(ctx + ": expected \"substring\" or \"replace\"")
  }
}

///|
fn decode_fixpoint(json : @json.Json) -> FixpointPolicy raise RuleError {
  let obj = expect_object(json, "fixpoint")
  check_keys(
    obj,
    [
      "enabled", "maxIterations", "max_iterations", "maxGrowthRatio", "max_growth_ratio",
      "enforceSyntaxGuard", "enforce_syntax_guard", "enableIncremental", "enable_incremental",
    ],
    "fixpoint",
  )
  let enabled = match obj.get("enabled") {
    Some(v) => Some(expect_bool(v, "fixpoint.enabled"))
    None => None
  }
  let max_iterations = match
    obj_get_any(obj, ["maxIterations", "max_iterations"]) {
    Some(v) => Some(expect_int(v, "fixpoint.maxIterations"))
    None => None
  }
  let max_growth_ratio = match
    obj_get_any(obj, ["maxGrowthRatio", "max_growth_ratio"]) {
    Some(v) =>
      match v {
        Number(n, ..) => Some(n)
        _ => raise schema_error("fixpoint.maxGrowthRatio: expected a number")
      }
    None => None
  }
  let enforce_syntax_guard = match
    obj_get_any(obj, ["enforceSyntaxGuard", "enforce_syntax_guard"]) {
    Some(v) => Some(expect_bool(v, "fixpoint.enforceSyntaxGuard"))
    None => None
  }
  let enable_incremental = match
    obj_get_any(obj, ["enableIncremental", "enable_incremental"]) {
    Some(v) => Some(expect_bool(v, "fixpoint.enableIncremental"))
    None => None
  }
  {
    enabled,
    max_iterations,
    max_growth_ratio,
    enforce_syntax_guard,
    enable_incremental,
  }
}

///|
fn decode_fix(json : @json.Json) -> String raise RuleError {
  match json {
    String(template) => template
    Object(obj) => {
      unsupported_if_present(
        obj,
        ["expandStart", "expand_start"],
        "fix.expandStart",
      )
      unsupported_if_present(obj, ["expandEnd", "expand_end"], "fix.expandEnd")
      check_keys(obj, ["template"], "fix")
      match obj.get("template") {
        Some(v) => expect_string(v, "fix.template")
        None => raise schema_error("fix: missing \"template\"")
      }
    }
    _ => raise schema_error("fix: expected a string or an object")
  }
}

///|
fn decode_rule_object(
  obj : Map[String, @json.Json],
) -> RuleNode raise RuleError {
  unsupported_if_present(obj, ["nthChild", "nth_child"], "nthChild")
  check_keys(
    obj,
    [
      "pattern", "kind", "regex", "inside", "has", "follows", "precedes", "all",
      "any", "not", "matches", "stopBy", "stop_by", "field",
    ],
    "rule",
  )
  let parts : Array[RuleNode] = Array()
  match obj.get("pattern") {
    Some(v) => parts.push(Pattern(decode_pattern_spec(v)))
    None => ()
  }
  match obj.get("kind") {
    Some(v) => parts.push(Kind(expect_string(v, "rule.kind")))
    None => ()
  }
  match obj.get("regex") {
    Some(v) => parts.push(Regex(expect_string(v, "rule.regex")))
    None => ()
  }
  match obj.get("inside") {
    Some(v) =>
      parts.push(Inside(decode_relation(expect_object(v, "rule.inside"))))
    None => ()
  }
  match obj.get("has") {
    Some(v) => parts.push(Has(decode_relation(expect_object(v, "rule.has"))))
    None => ()
  }
  match obj.get("follows") {
    Some(v) =>
      parts.push(Follows(decode_relation(expect_object(v, "rule.follows"))))
    None => ()
  }
  match obj.get("precedes") {
    Some(v) =>
      parts.push(Precedes(decode_relation(expect_object(v, "rule.precedes"))))
    None => ()
  }
  match obj.get("all") {
    Some(v) => {
      let arr = expect_array(v, "rule.all")
      let inner : Array[RuleNode] = Array()
      for i = 0; i < arr.length(); i = i + 1 {
        inner.push(decode_rule(arr[i]))
      }
      if inner.is_empty() {
        raise schema_error("rule.all: must not be empty")
      }
      parts.push(All(inner))
    }
    None => ()
  }
  match obj.get("any") {
    Some(v) => {
      let arr = expect_array(v, "rule.any")
      let inner : Array[RuleNode] = Array()
      for i = 0; i < arr.length(); i = i + 1 {
        inner.push(decode_rule(arr[i]))
      }
      if inner.is_empty() {
        raise schema_error("rule.any: must not be empty")
      }
      parts.push(Any(inner))
    }
    None => ()
  }
  match obj.get("not") {
    Some(v) => parts.push(Not(decode_rule(v)))
    None => ()
  }
  match obj.get("matches") {
    Some(v) => parts.push(Matches(expect_string(v, "rule.matches")))
    None => ()
  }
  if parts.is_empty() {
    raise schema_error("rule: object contains no rule fields")
  }
  if parts.length() == 1 {
    parts[0]
  } else {
    All(parts)
  }
}

///|
/// Decode one `RuleObj` (string shorthand or object form).
pub fn decode_rule(json : @json.Json) -> RuleNode raise RuleError {
  match json {
    String(code) => Pattern(PatternSpec::simple(code))
    Object(obj) => decode_rule_object(obj)
    _ => raise schema_error("rule: expected a string or an object")
  }
}

///|
/// Decode a full v0.1 rule configuration from a JSON value.
pub fn RuleConfig::from_json(json : @json.Json) -> RuleConfig raise RuleError {
  let obj = expect_object(json, "rule config")
  unsupported_if_present(obj, ["rewriters"], "rewriters")
  check_keys(
    obj,
    [
      "id", "language", "severity", "message", "note", "url", "files", "ignores",
      "utils", "rule", "constraints", "transform", "fix", "fixpoint",
    ],
    "rule config",
  )
  let id = match obj.get("id") {
    Some(v) => expect_string(v, "id")
    None => raise schema_error("missing required field \"id\"")
  }
  let language = match obj.get("language") {
    Some(v) => @cst.LangId::from_name(expect_string(v, "language"))
    None => raise schema_error("missing required field \"language\"")
  }
  let severity = match obj.get("severity") {
    Some(v) => {
      let name = expect_string(v, "severity")
      match Severity::from_name(name) {
        Some(s) => s
        None => raise schema_error("severity: unknown value \"" + name + "\"")
      }
    }
    None => Warning
  }
  let message = match obj.get("message") {
    Some(v) => expect_string(v, "message")
    None => ""
  }
  let note = match obj.get("note") {
    Some(v) => Some(expect_string(v, "note"))
    None => None
  }
  let url = match obj.get("url") {
    Some(v) => Some(expect_string(v, "url"))
    None => None
  }
  let files = match obj.get("files") {
    Some(v) => expect_string_array(v, "files")
    None => []
  }
  let ignores = match obj.get("ignores") {
    Some(v) => expect_string_array(v, "ignores")
    None => []
  }
  let utils : Map[String, RuleNode] = Map([])
  match obj.get("utils") {
    Some(v) => {
      let util_obj = expect_object(v, "utils")
      for key in util_obj.keys() {
        utils.set(key, decode_rule(util_obj[key]))
      }
    }
    None => ()
  }
  let rule = match obj.get("rule") {
    Some(v) => decode_rule(v)
    None => raise schema_error("missing required field \"rule\"")
  }
  let constraints : Map[String, RuleNode] = Map([])
  match obj.get("constraints") {
    Some(v) => {
      let c_obj = expect_object(v, "constraints")
      for key in c_obj.keys() {
        let name = if key.has_prefix("$") { key[1:].to_owned() } else { key }
        constraints.set(name, decode_rule(c_obj[key]))
      }
    }
    None => ()
  }
  let transform : Map[String, TransformOp] = Map([])
  match obj.get("transform") {
    Some(v) => {
      let t_obj = expect_object(v, "transform")
      for key in t_obj.keys() {
        let name = if key.has_prefix("$") { key[1:].to_owned() } else { key }
        transform.set(name, decode_transform(t_obj[key], "transform." + key))
      }
    }
    None => ()
  }
  let fix = match obj.get("fix") {
    Some(v) => Some(decode_fix(v))
    None => None
  }
  let fixpoint = match obj.get("fixpoint") {
    Some(v) => Some(decode_fixpoint(v))
    None => None
  }
  {
    id,
    language,
    severity,
    message,
    note,
    url,
    files,
    ignores,
    utils,
    rule,
    constraints,
    transform,
    fix,
    fixpoint,
  }
}

///|
/// Parse a rule from a JSON string.
pub fn parse_rule_json(text : StringView) -> RuleConfig raise RuleError {
  let json = @json.parse(text) catch {
    e => raise schema_error("JSON parse error: " + Show::to_string(e))
  }
  RuleConfig::from_json(json)
}

// ---------------------------------------------------------------------------
// Serialization
// ---------------------------------------------------------------------------

///|
fn pattern_spec_to_json(spec : PatternSpec) -> @json.Json {
  if spec.context is None &&
    spec.selector is None &&
    spec.strictness is Smart &&
    spec.expando_char is None {
    return @json.Json::string(spec.code)
  }
  let obj : Map[String, @json.Json] = Map([])
  obj.set("code", @json.Json::string(spec.code))
  match spec.context {
    Some(v) => obj.set("context", @json.Json::string(v))
    None => ()
  }
  match spec.selector {
    Some(v) => obj.set("selector", @json.Json::string(v))
    None => ()
  }
  if spec.strictness != Smart {
    obj.set("strictness", @json.Json::string(spec.strictness.name()))
  }
  match spec.expando_char {
    Some(c) => obj.set("expandoChar", @json.Json::string(c.to_string()))
    None => ()
  }
  @json.Json::object(obj)
}

///|
fn stop_by_to_json(stop_by : StopBy) -> @json.Json {
  match stop_by {
    Neighbor => @json.Json::string("neighbor")
    End => @json.Json::string("end")
    Until(rule) => rule_to_json_object(rule)
  }
}

///|
fn relation_to_json(spec : RelationSpec) -> @json.Json {
  let obj = match rule_to_json_object(spec.rule) {
    Object(o) => o.copy()
    _ => Map([])
  }
  match spec.stop_by {
    Neighbor => ()
    _ => obj.set("stopBy", stop_by_to_json(spec.stop_by))
  }
  match spec.field {
    Some(f) => obj.set("field", @json.Json::string(f))
    None => ()
  }
  @json.Json::object(obj)
}

///|
fn rule_to_json_object(rule : RuleNode) -> @json.Json {
  let obj : Map[String, @json.Json] = Map([])
  match rule {
    Pattern(spec) => obj.set("pattern", pattern_spec_to_json(spec))
    Kind(name) => obj.set("kind", @json.Json::string(name))
    Regex(code) => obj.set("regex", @json.Json::string(code))
    Inside(spec) => obj.set("inside", relation_to_json(spec))
    Has(spec) => obj.set("has", relation_to_json(spec))
    Follows(spec) => obj.set("follows", relation_to_json(spec))
    Precedes(spec) => obj.set("precedes", relation_to_json(spec))
    All(nodes) => {
      let arr : Array[@json.Json] = Array()
      for n in nodes {
        arr.push(rule_to_json(n))
      }
      obj.set("all", @json.Json::array(arr))
    }
    Any(nodes) => {
      let arr : Array[@json.Json] = Array()
      for n in nodes {
        arr.push(rule_to_json(n))
      }
      obj.set("any", @json.Json::array(arr))
    }
    Not(node) => obj.set("not", rule_to_json(node))
    Matches(name) => obj.set("matches", @json.Json::string(name))
  }
  @json.Json::object(obj)
}

///|
pub fn rule_to_json(rule : RuleNode) -> @json.Json {
  match rule {
    Pattern(spec) => {
      // A default pattern uses the bare-string shorthand; an object-form
      // pattern must stay wrapped in `pattern` so it can be decoded again.
      let encoded = pattern_spec_to_json(spec)
      match encoded {
        String(_) => encoded
        _ => rule_to_json_object(rule)
      }
    }
    _ => rule_to_json_object(rule)
  }
}

///|
fn transform_to_json(op : TransformOp) -> @json.Json {
  let outer : Map[String, @json.Json] = Map([])
  let inner : Map[String, @json.Json] = Map([])
  match op {
    Substring(source~, start_char~, end_char~) => {
      inner.set("source", @json.Json::string(source))
      match start_char {
        Some(v) => inner.set("startChar", @json.Json::number(v.to_double()))
        None => ()
      }
      match end_char {
        Some(v) => inner.set("endChar", @json.Json::number(v.to_double()))
        None => ()
      }
      outer.set("substring", @json.Json::object(inner))
    }
    Replace(source~, regex~, by~, replace_all~) => {
      inner.set("source", @json.Json::string(source))
      inner.set("regex", @json.Json::string(regex))
      inner.set("by", @json.Json::string(by))
      inner.set("replaceAll", @json.Json::boolean(replace_all))
      outer.set("replace", @json.Json::object(inner))
    }
  }
  @json.Json::object(outer)
}

///|
fn fixpoint_to_json(policy : FixpointPolicy) -> @json.Json {
  let obj : Map[String, @json.Json] = Map([])
  match policy.enabled {
    Some(v) => obj.set("enabled", @json.Json::boolean(v))
    None => ()
  }
  match policy.max_iterations {
    Some(v) => obj.set("maxIterations", @json.Json::number(v.to_double()))
    None => ()
  }
  match policy.max_growth_ratio {
    Some(v) => obj.set("maxGrowthRatio", @json.Json::number(v))
    None => ()
  }
  match policy.enforce_syntax_guard {
    Some(v) => obj.set("enforceSyntaxGuard", @json.Json::boolean(v))
    None => ()
  }
  match policy.enable_incremental {
    Some(v) => obj.set("enableIncremental", @json.Json::boolean(v))
    None => ()
  }
  @json.Json::object(obj)
}

///|
/// Serialize a rule configuration back to camelCase JSON.
pub fn RuleConfig::to_json(self : RuleConfig) -> @json.Json {
  let obj : Map[String, @json.Json] = Map([])
  obj.set("id", @json.Json::string(self.id))
  obj.set("language", @json.Json::string(self.language.name()))
  obj.set("severity", @json.Json::string(self.severity.name()))
  if self.message != "" {
    obj.set("message", @json.Json::string(self.message))
  }
  match self.note {
    Some(v) => obj.set("note", @json.Json::string(v))
    None => ()
  }
  match self.url {
    Some(v) => obj.set("url", @json.Json::string(v))
    None => ()
  }
  if !self.files.is_empty() {
    let arr : Array[@json.Json] = Array()
    for f in self.files {
      arr.push(@json.Json::string(f))
    }
    obj.set("files", @json.Json::array(arr))
  }
  if !self.ignores.is_empty() {
    let arr : Array[@json.Json] = Array()
    for f in self.ignores {
      arr.push(@json.Json::string(f))
    }
    obj.set("ignores", @json.Json::array(arr))
  }
  if !self.utils.is_empty() {
    let utils : Map[String, @json.Json] = Map([])
    for k, v in self.utils {
      utils.set(k, rule_to_json(v))
    }
    obj.set("utils", @json.Json::object(utils))
  }
  obj.set("rule", rule_to_json(self.rule))
  if !self.constraints.is_empty() {
    let constraints : Map[String, @json.Json] = Map([])
    for k, v in self.constraints {
      constraints.set(k, rule_to_json(v))
    }
    obj.set("constraints", @json.Json::object(constraints))
  }
  if !self.transform.is_empty() {
    let transforms : Map[String, @json.Json] = Map([])
    for k, v in self.transform {
      transforms.set(k, transform_to_json(v))
    }
    obj.set("transform", @json.Json::object(transforms))
  }
  match self.fix {
    Some(v) => obj.set("fix", @json.Json::string(v))
    None => ()
  }
  match self.fixpoint {
    Some(v) => obj.set("fixpoint", fixpoint_to_json(v))
    None => ()
  }
  @json.Json::object(obj)
}

///|
/// Serialize a rule configuration to compact JSON text.
pub fn RuleConfig::to_json_string(self : RuleConfig) -> String {
  self.to_json().stringify()
}
