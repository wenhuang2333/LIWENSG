///|
fn cov_parse_err(text : String) -> @rule.RuleError {
  let _ = @rule.parse_rule_json(text) catch { e => return e }
  abort("expected an error for: " + text)
}

///|
fn cov_assert_err(text : String, needle : String) -> Unit {
  let msg = Show::to_string(cov_parse_err(text))
  if !msg.contains(needle) {
    abort(
      "for " +
      text +
      " expected error containing \"" +
      needle +
      "\", got: " +
      msg,
    )
  }
}

///|
fn cov_parse_ok(text : String) -> @rule.RuleConfig {
  @rule.parse_rule_json(text) catch {
    e => abort("unexpected rule error: " + Show::to_string(e))
  }
}

///|
/// Top-level shape and required-field failures.
test "coverage: rule config top-level schema errors" {
  cov_assert_err("[]", "rule config: expected an object")
  cov_assert_err("\"just a string\"", "rule config: expected an object")
  cov_assert_err("{", "JSON parse error")
  cov_assert_err(
    "{ \"language\": \"ts\", \"rule\": \"x\" }", "missing required field \"id\"",
  )
  cov_assert_err(
    "{ \"id\": 1, \"language\": \"ts\", \"rule\": \"x\" }", "id: expected a string",
  )
  cov_assert_err(
    "{ \"id\": \"r\", \"rule\": \"x\" }", "missing required field \"language\"",
  )
  cov_assert_err(
    "{ \"id\": \"r\", \"language\": 1, \"rule\": \"x\" }", "language: expected a string",
  )
  cov_assert_err(
    "{ \"id\": \"r\", \"language\": \"ts\" }", "missing required field \"rule\"",
  )
  cov_assert_err(
    "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": \"x\", \"rewriters\": {} }",
    "rewriters",
  )
  cov_assert_err(
    "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": \"x\", \"bogus\": 1 }", "unknown field \"bogus\"",
  )
}

///|
/// Optional scalar / list fields with the wrong JSON type.
test "coverage: rule config optional field type errors" {
  let base = "\"id\": \"r\", \"language\": \"ts\", \"rule\": \"x\""
  cov_assert_err(
    "{ " + base + ", \"severity\": 1 }",
    "severity: expected a string",
  )
  cov_assert_err(
    "{ " + base + ", \"severity\": \"fatal\" }",
    "severity: unknown value \"fatal\"",
  )
  cov_assert_err(
    "{ " + base + ", \"message\": 1 }",
    "message: expected a string",
  )
  cov_assert_err("{ " + base + ", \"note\": 1 }", "note: expected a string")
  cov_assert_err("{ " + base + ", \"url\": 1 }", "url: expected a string")
  cov_assert_err("{ " + base + ", \"files\": 1 }", "files: expected an array")
  cov_assert_err(
    "{ " + base + ", \"files\": [1] }",
    "files[0]: expected a string",
  )
  cov_assert_err(
    "{ " + base + ", \"ignores\": 1 }",
    "ignores: expected an array",
  )
  cov_assert_err(
    "{ " + base + ", \"ignores\": [\"a\", 2] }",
    "ignores[1]: expected a string",
  )
  cov_assert_err("{ " + base + ", \"utils\": [] }", "utils: expected an object")
  cov_assert_err(
    "{ " + base + ", \"utils\": { \"u\": 1 } }",
    "rule: expected a string or an object",
  )
  cov_assert_err(
    "{ " + base + ", \"constraints\": [] }",
    "constraints: expected an object",
  )
  cov_assert_err(
    "{ " + base + ", \"transform\": [] }",
    "transform: expected an object",
  )
}

///|
/// `rule` object decoding: every leaf and composite shape rejects bad input.
test "coverage: rule object schema errors" {
  let wrap = fn(rule : String) {
    "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": " + rule + " }"
  }
  cov_assert_err(wrap("1"), "rule: expected a string or an object")
  cov_assert_err(wrap("{}"), "rule: object contains no rule fields")
  cov_assert_err(wrap("{ \"nthChild\": 1 }"), "nthChild")
  cov_assert_err(wrap("{ \"kind\": 1 }"), "rule.kind: expected a string")
  cov_assert_err(wrap("{ \"regex\": 1 }"), "rule.regex: expected a string")
  cov_assert_err(wrap("{ \"matches\": 1 }"), "rule.matches: expected a string")
  cov_assert_err(wrap("{ \"all\": 1 }"), "rule.all: expected an array")
  cov_assert_err(wrap("{ \"all\": [] }"), "rule.all: must not be empty")
  cov_assert_err(wrap("{ \"any\": 1 }"), "rule.any: expected an array")
  cov_assert_err(wrap("{ \"any\": [] }"), "rule.any: must not be empty")
  cov_assert_err(wrap("{ \"not\": 1 }"), "rule: expected a string or an object")
  cov_assert_err(wrap("{ \"inside\": 1 }"), "rule.inside: expected an object")
  cov_assert_err(wrap("{ \"has\": 1 }"), "rule.has: expected an object")
  cov_assert_err(wrap("{ \"follows\": 1 }"), "rule.follows: expected an object")
  cov_assert_err(
    wrap("{ \"precedes\": 1 }"),
    "rule.precedes: expected an object",
  )
  cov_assert_err(
    wrap("{ \"inside\": { \"kind\": \"a\", \"field\": 1 } }"),
    "relation.field: expected a string",
  )
  cov_assert_err(
    wrap("{ \"inside\": { \"kind\": \"a\", \"stopBy\": \"bogus\" } }"),
    "stopBy: unknown value \"bogus\"",
  )
}

///|
/// `pattern` object decoding rejects bad field types and unknown strictness.
test "coverage: pattern spec schema errors" {
  let wrap = fn(pattern : String) {
    "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"pattern\": " +
    pattern +
    " } }"
  }
  cov_assert_err(wrap("1"), "pattern: expected a string or an object")
  cov_assert_err(wrap("{}"), "pattern: missing required field \"code\"")
  cov_assert_err(wrap("{ \"code\": 1 }"), "pattern.code: expected a string")
  cov_assert_err(
    wrap("{ \"code\": \"$A\", \"context\": 1 }"),
    "pattern.context: expected a string",
  )
  cov_assert_err(
    wrap("{ \"code\": \"$A\", \"selector\": 1 }"),
    "pattern.selector: expected a string",
  )
  cov_assert_err(
    wrap("{ \"code\": \"$A\", \"strictness\": \"loose\" }"),
    "pattern.strictness: unknown strictness \"loose\"",
  )
  cov_assert_err(
    wrap("{ \"code\": \"$A\", \"expandoChar\": \"ab\" }"),
    "pattern.expandoChar: expected a single character",
  )
  cov_assert_err(
    wrap("{ \"code\": \"$A\", \"expandoChar\": 1 }"),
    "pattern.expandoChar: expected a string",
  )
  cov_assert_err(
    wrap("{ \"code\": \"$A\", \"nope\": 1 }"),
    "pattern: unknown field \"nope\"",
  )
  // Strictness defaults to Smart when the object omits the key.
  let cfg = cov_parse_ok(
    "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"pattern\": { \"code\": \"$A\" } } }",
  )
  match cfg.rule {
    Pattern(spec) => assert_eq(spec.strictness, @rule.MatchStrictness::Smart)
    _ => abort("expected Pattern")
  }
}

///|
/// `fix` accepts a string or an object with only `template`.
test "coverage: fix schema errors" {
  let base = "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": \"x\", \"fix\": "
  cov_assert_err(base + "1 }", "fix: expected a string or an object")
  cov_assert_err(base + "{} }", "fix: missing \"template\"")
  cov_assert_err(
    base + "{ \"template\": 1 } }",
    "fix.template: expected a string",
  )
  cov_assert_err(
    base + "{ \"template\": \"a\", \"extra\": 1 } }",
    "fix: unknown field \"extra\"",
  )
}

///|
/// `fixpoint` object type errors for every optional field.
test "coverage: fixpoint schema errors" {
  let base = "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": \"x\", \"fixpoint\": "
  cov_assert_err(base + "1 }", "fixpoint: expected an object")
  cov_assert_err(
    base + "{ \"bogus\": 1 } }",
    "fixpoint: unknown field \"bogus\"",
  )
  cov_assert_err(
    base + "{ \"enabled\": 1 } }",
    "fixpoint.enabled: expected a boolean",
  )
  cov_assert_err(
    base + "{ \"maxIterations\": \"x\" } }",
    "fixpoint.maxIterations: expected a number",
  )
  cov_assert_err(
    base + "{ \"maxGrowthRatio\": \"x\" } }",
    "fixpoint.maxGrowthRatio: expected a number",
  )
  cov_assert_err(
    base + "{ \"enforceSyntaxGuard\": 1 } }",
    "fixpoint.enforceSyntaxGuard: expected a boolean",
  )
  cov_assert_err(
    base + "{ \"enableIncremental\": 1 } }",
    "fixpoint.enableIncremental: expected a boolean",
  )
}

///|
/// `transform` object type errors, including missing required inner fields.
test "coverage: transform schema errors" {
  let wrap = fn(t : String) {
    "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": \"x\", \"transform\": { \"T\": " +
    t +
    " } }"
  }
  cov_assert_err(wrap("1"), "transform.T: expected an object")
  cov_assert_err(
    wrap("{}"),
    "transform.T: expected \"substring\" or \"replace\"",
  )
  cov_assert_err(wrap("{ \"convert\": {} }"), "transform.convert")
  cov_assert_err(wrap("{ \"rewrite\": {} }"), "transform.rewrite")
  cov_assert_err(
    wrap("{ \"substring\": 1 }"),
    "transform.T.substring: expected an object",
  )
  cov_assert_err(
    wrap("{ \"substring\": {} }"),
    "transform.T.substring: missing \"source\"",
  )
  cov_assert_err(
    wrap("{ \"substring\": { \"source\": 1 } }"),
    "transform.T.substring.source: expected a string",
  )
  cov_assert_err(
    wrap("{ \"substring\": { \"source\": \"$A\", \"startChar\": \"x\" } }"),
    "transform.T.substring.startChar: expected a number",
  )
  cov_assert_err(
    wrap("{ \"substring\": { \"source\": \"$A\", \"endChar\": \"x\" } }"),
    "transform.T.substring.endChar: expected a number",
  )
  cov_assert_err(
    wrap("{ \"substring\": { \"source\": \"$A\", \"extra\": 1 } }"),
    "transform.T.substring: unknown field \"extra\"",
  )
  cov_assert_err(
    wrap("{ \"replace\": 1 }"),
    "transform.T.replace: expected an object",
  )
  cov_assert_err(
    wrap("{ \"replace\": {} }"),
    "transform.T.replace: missing \"source\"",
  )
  cov_assert_err(
    wrap("{ \"replace\": { \"source\": \"$A\" } }"),
    "transform.T.replace: missing \"regex\"",
  )
  cov_assert_err(
    wrap("{ \"replace\": { \"source\": \"$A\", \"regex\": \"x\" } }"),
    "transform.T.replace: missing \"by\"",
  )
  cov_assert_err(
    wrap(
      "{ \"replace\": { \"source\": \"$A\", \"regex\": \"x\", \"by\": \"y\", \"replaceAll\": 1 } }",
    ),
    "transform.T.replace.replaceAll: expected a boolean",
  )
  cov_assert_err(
    wrap(
      "{ \"replace\": { \"source\": \"$A\", \"regex\": \"x\", \"by\": \"y\", \"extra\": 1 } }",
    ),
    "transform.T.replace: unknown field \"extra\"",
  )
}

///|
/// Snake-case aliases and complete transform/fixpoint round-trips exercise
/// every serialization arm, including defaulted optional fields.
test "coverage: full config serialization covers all JSON arms" {
  let text =
    #|{
    #|  "id": "cov", "language": "rs", "severity": "hint",
    #|  "message": "msg", "note": "n", "url": "https://e.x",
    #|  "files": ["a.rs"], "ignores": ["b.rs"],
    #|  "utils": { "u": { "kind": "u" } },
    #|  "constraints": { "$X": { "regex": "^x" } },
    #|  "rule": {
    #|    "all": [
    #|      { "pattern": { "code": "$A", "context": "fn", "selector": ".b", "strictness": "ast", "expandoChar": "$" } },
    #|      { "pattern": "$B" },
    #|      { "kind": "call" },
    #|      { "regex": "^c" },
    #|      { "inside": { "kind": "fn", "stopBy": "end", "field": "body" } },
    #|      { "has": { "kind": "id", "stopBy": { "kind": "boundary" } } },
    #|      { "follows": { "kind": "a" } },
    #|      { "precedes": { "kind": "b" } },
    #|      { "not": { "kind": "c" } },
    #|      { "matches": "m" },
    #|      { "any": [{ "kind": "d" }, { "kind": "e" }] }
    #|    ]
    #|  },
    #|  "transform": {
    #|    "SUB": { "substring": { "source": "$A", "start_char": 1, "end_char": 2 } },
    #|    "SUB2": { "substring": { "source": "$B" } },
    #|    "REP": { "replace": { "source": "$C", "regex": "x", "by": "y", "replaceAll": true } },
    #|    "REP2": { "replace": { "source": "$D", "regex": "x", "by": "y" } }
    #|  },
    #|  "fix": "$SUB",
    #|  "fixpoint": {
    #|    "enabled": true, "max_iterations": 4, "max_growth_ratio": 1.5,
    #|    "enforce_syntax_guard": false, "enable_incremental": true
    #|  }
    #|}
  let cfg = cov_parse_ok(text)
  assert_eq(cfg.note, Some("n"))
  assert_eq(cfg.url, Some("https://e.x"))
  assert_eq(cfg.transform.length(), 4)
  let rendered = cfg.to_json_string()
  assert_true(rendered.contains("\"expandoChar\":\"$\""))
  assert_true(rendered.contains("\"strictness\":\"ast\""))
  assert_true(rendered.contains("\"stopBy\":\"end\""))
  assert_true(rendered.contains("\"stopBy\":{\"kind\":\"boundary\"}"))
  assert_true(rendered.contains("\"matches\":\"m\""))
  assert_true(rendered.contains("\"startChar\":1"))
  assert_true(rendered.contains("\"endChar\":2"))
  assert_true(rendered.contains("\"replaceAll\":true"))
  assert_true(rendered.contains("\"maxGrowthRatio\":1.5"))
  assert_true(rendered.contains("\"enforceSyntaxGuard\":false"))
  assert_true(rendered.contains("\"enableIncremental\":true"))
  // The serialized form must decode back to an equal string.
  let again = cov_parse_ok(rendered)
  assert_eq(again.id, "cov")
  assert_eq(again.note, Some("n"))
  assert_eq(again.transform.length(), 4)
  assert_eq(again.to_json_string(), rendered)
}

///|
/// Minimal config serialization exercises all `None` / empty arms.
test "coverage: minimal config serialization omits optional fields" {
  let cfg = @rule.RuleConfig::new(
    "min",
    @cst.LangId::Json,
    @rule.RuleNode::kind("null"),
  )
  // A plain Pattern with default strictness serializes to a bare string.
  let plain = @rule.RuleConfig::new(
    "p",
    @cst.LangId::MoonBit,
    @rule.RuleNode::pattern("$A"),
  )
  assert_true(plain.to_json_string().contains("\"rule\":\"$A\""))
  let rendered = cfg.to_json_string()
  assert_true(rendered.contains("\"severity\":\"warning\""))
  assert_true(!rendered.contains("\"note\""))
  assert_true(!rendered.contains("\"url\""))
  assert_true(!rendered.contains("\"files\""))
  assert_true(!rendered.contains("\"ignores\""))
  assert_true(!rendered.contains("\"utils\""))
  assert_true(!rendered.contains("\"constraints\""))
  assert_true(!rendered.contains("\"transform\""))
  assert_true(!rendered.contains("\"fix\""))
  assert_true(!rendered.contains("\"fixpoint\""))
  assert_true(!rendered.contains("\"message\""))
  assert_eq(cfg.to_json().stringify(), rendered)
}
