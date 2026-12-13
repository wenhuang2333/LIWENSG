///|
/// Errors produced by the YAML front-end. Parsing, document-shape and rule
/// schema problems are kept distinct so callers can report precise diagnostics.
pub(all) suberror YamlRuleError {
  YamlParseError(String)
  YamlShapeError(String)
  RuleSchemaError(String)
}

///|
pub impl Show for YamlRuleError with fn output(self, logger) {
  match self {
    YamlParseError(detail) => logger.write_string("yaml parse error: " + detail)
    YamlShapeError(detail) =>
      logger.write_string("yaml rule document error: " + detail)
    RuleSchemaError(detail) =>
      logger.write_string("rule schema error: " + detail)
  }
}

///|
fn yaml_parse_error(err : @yaml.ParseError) -> YamlRuleError {
  YamlParseError(err.to_string())
}

///|
fn path_key(path : String, key : String) -> String {
  if path == "$" {
    "$." + key
  } else {
    path + "." + key
  }
}

///|
fn key_to_string(key : @yaml.Yaml, path : String) -> String raise YamlRuleError {
  match key {
    @yaml.Yaml::String(s) => s
    @yaml.Yaml::Int(i) => i.to_string()
    @yaml.Yaml::Bool(b) => b.to_string()
    @yaml.Yaml::Null =>
      raise YamlShapeError(path + ": null mapping keys are not supported")
    _ => raise YamlShapeError(path + ": mapping keys must be scalars")
  }
}

///|
/// Convert one resolved YAML value into the JSON model consumed by the rule
/// codec. Every unsupported construct fails with a path-qualified diagnostic
/// instead of silently changing meaning.
pub fn yaml_to_json(value : @yaml.Yaml) -> @json.Json raise YamlRuleError {
  yaml_to_json_at(value, "$")
}

///|
fn yaml_to_json_at(
  value : @yaml.Yaml,
  path : String,
) -> @json.Json raise YamlRuleError {
  match value {
    @yaml.Yaml::Null => @json.Json::null()
    @yaml.Yaml::Bool(b) => @json.Json::boolean(b)
    @yaml.Yaml::Int(i) => @json.Json::number(i.to_double(), repr=i.to_string())
    @yaml.Yaml::Float(f) => @json.Json::number(f)
    @yaml.Yaml::String(s) => @json.Json::string(s)
    @yaml.Yaml::Binary(_) =>
      raise YamlShapeError(path + ": binary scalars are not supported in rules")
    @yaml.Yaml::Seq(items) => {
      let out : Array[@json.Json] = []
      let mut index = 0
      for item in items {
        out.push(yaml_to_json_at(item, path + "[" + index.to_string() + "]"))
        index = index + 1
      }
      @json.Json::array(out)
    }
    @yaml.Yaml::Map(pairs) => {
      let out : Map[String, @json.Json] = Map([])
      for pair in pairs {
        let key = key_to_string(pair.0, path)
        let key_path = path_key(path, key)
        if out.contains(key) {
          raise YamlShapeError(key_path + ": duplicate mapping key")
        }
        out[key] = yaml_to_json_at(pair.1, key_path)
      }
      @json.Json::object(out)
    }
    @yaml.Yaml::Alias(name) =>
      raise YamlShapeError(path + ": unresolved alias \"" + name + "\"")
    @yaml.Yaml::Anchor(value~, ..) => yaml_to_json_at(value, path)
    @yaml.Yaml::Tagged(value~, ..) => yaml_to_json_at(value, path)
  }
}

///|
fn resolve_document(doc : @yaml.Yaml) -> @yaml.Yaml raise YamlRuleError {
  @yaml.resolve_aliases(doc) catch {
    err => raise yaml_parse_error(err)
  }
}

///|
fn is_null_document(doc : @yaml.Yaml) -> Bool {
  match doc {
    @yaml.Yaml::Null => true
    @yaml.Yaml::Tagged(value~, ..) => is_null_document(value)
    _ => false
  }
}

///|
fn parse_documents(text : String) -> Array[@yaml.Yaml] raise YamlRuleError {
  let docs = @yaml.parse_yaml_stream(text) catch {
    err => raise yaml_parse_error(err)
  }
  let out : Array[@yaml.Yaml] = []
  for doc in docs {
    if !is_null_document(doc) {
      out.push(resolve_document(doc))
    }
  }
  out
}

///|
/// Parse a YAML document into the JSON value of a single rule. This is useful
/// for diagnostics and for re-using the frozen JSON codec directly.
pub fn rule_yaml_to_json(text : String) -> @json.Json raise YamlRuleError {
  let docs = parse_documents(text)
  if docs.length() == 0 {
    raise YamlShapeError("no rule document found")
  }
  if docs.length() > 1 {
    raise YamlShapeError(
      "expected exactly one rule document, found " + docs.length().to_string(),
    )
  }
  yaml_to_json(docs[0])
}

///|
/// Parse exactly one YAML rule document.
pub fn parse_rule_yaml(text : String) -> @rule.RuleConfig raise YamlRuleError {
  let json = rule_yaml_to_json(text)
  @rule.RuleConfig::from_json(json) catch {
    err => raise RuleSchemaError(Show::to_string(err))
  }
}

///|
/// Parse a multi-document YAML stream (`---` separated). Null-only documents
/// (for example a file containing just comments) are ignored.
pub fn parse_rules_yaml(
  text : String,
) -> Array[@rule.RuleConfig] raise YamlRuleError {
  let docs = parse_documents(text)
  let out : Array[@rule.RuleConfig] = []
  let mut index = 0
  for doc in docs {
    let json = yaml_to_json_at(doc, "$[" + index.to_string() + "]")
    let cfg = @rule.RuleConfig::from_json(json) catch {
      err => raise RuleSchemaError(Show::to_string(err))
    }
    out.push(cfg)
    index = index + 1
  }
  out
}

///|
/// Parse one YAML rule and serialize the normalized v0.1 JSON form. Handy for
/// round-trip tests and for emitting canonical rule files.
pub fn rule_yaml_to_json_string(text : String) -> String raise YamlRuleError {
  let rule = parse_rule_yaml(text)
  rule.to_json_string()
}
