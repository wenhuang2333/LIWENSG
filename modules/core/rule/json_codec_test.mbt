///|
fn parse_ok(text : String) -> @rule.RuleConfig {
  let cfg = @rule.parse_rule_json(text) catch {
    e => abort("unexpected rule error: " + Show::to_string(e))
  }
  cfg
}

///|
fn parse_err(text : String) -> @rule.RuleError {
  let _ = @rule.parse_rule_json(text) catch { e => return e }
  abort("expected a rule error")
}

///|
test "camelCase rule decodes every v0.1 field" {
  let text =
    #|{
    #|  "id": "mbt-sub",
    #|  "language": "mbt",
    #|  "severity": "error",
    #|  "message": "prefer $NEW",
    #|  "note": "migration note",
    #|  "url": "https://example.com/r",
    #|  "files": ["src/**/*.mbt"],
    #|  "ignores": ["**/*_test.mbt"],
    #|  "utils": { "isLiteral": { "kind": "constant_expr" } },
    #|  "rule": {
    #|    "pattern": { "code": "$A.sub($B)", "strictness": "smart", "expandoChar": "$" },
    #|    "inside": { "kind": "fn_decl", "stopBy": "end", "field": "body" },
    #|    "not": { "kind": "test_decl" }
    #|  },
    #|  "constraints": { "B": { "regex": "^[0-9]+$" } },
    #|  "transform": {
    #|    "NEW": { "replace": { "source": "$B", "regex": "^0+", "by": "", "replaceAll": true } },
    #|    "HEAD": { "substring": { "source": "$NEW", "startChar": 0, "endChar": 2 } }
    #|  },
    #|  "fix": "count.exact_view($NEW)",
    #|  "fixpoint": {
    #|    "enabled": true,
    #|    "maxIterations": 8,
    #|    "maxGrowthRatio": 2.5,
    #|    "enforceSyntaxGuard": true,
    #|    "enableIncremental": false
    #|  }
    #|}
  let cfg = parse_ok(text)
  assert_eq(cfg.id, "mbt-sub")
  assert_eq(cfg.language, @cst.LangId::MoonBit)
  assert_eq(cfg.severity, @rule.Severity::Error)
  assert_eq(cfg.files.length(), 1)
  assert_eq(cfg.ignores.length(), 1)
  assert_eq(cfg.utils.length(), 1)
  assert_eq(cfg.constraints.length(), 1)
  assert_eq(cfg.transform.length(), 2)
  assert_eq(cfg.fix, Some("count.exact_view($NEW)"))
  // rule is an implicit All of [Pattern, Inside, Not] (pattern first bucket).
  match cfg.rule {
    All(nodes) => {
      assert_eq(nodes.length(), 3)
      assert_true(nodes[0] is Pattern(_))
      assert_true(nodes[1] is Inside(_))
      assert_true(nodes[2] is Not(_))
      match nodes[0] {
        Pattern(spec) => {
          assert_eq(spec.code, "$A.sub($B)")
          assert_eq(spec.strictness, @rule.MatchStrictness::Smart)
          assert_eq(spec.expando_char, Some('$'))
        }
        _ => abort("expected pattern")
      }
      match nodes[1] {
        Inside(rel) => {
          assert_true(rel.stop_by is End)
          assert_eq(rel.field, Some("body"))
        }
        _ => abort("expected inside")
      }
    }
    _ => abort("expected All")
  }
  match cfg.transform["NEW"] {
    Replace(source~, regex~, by~, replace_all~) => {
      assert_eq(source, "$B")
      assert_eq(regex, "^0+")
      assert_eq(by, "")
      assert_true(replace_all)
    }
    _ => abort("expected replace")
  }
  match cfg.transform["HEAD"] {
    Substring(source~, start_char~, end_char~) => {
      assert_eq(source, "$NEW")
      assert_eq(start_char, Some(0))
      assert_eq(end_char, Some(2))
    }
    _ => abort("expected substring")
  }
  match cfg.fixpoint {
    Some(fp) => {
      assert_eq(fp.enabled, Some(true))
      assert_eq(fp.max_iterations, Some(8))
      assert_eq(fp.max_growth_ratio, Some(2.5))
      assert_eq(fp.enforce_syntax_guard, Some(true))
      assert_eq(fp.enable_incremental, Some(false))
    }
    None => abort("expected fixpoint")
  }
}

///|
test "snake_case aliases are accepted" {
  let text =
    #|{
    #|  "id": "py-snake",
    #|  "language": "py",
    #|  "rule": { "kind": "call", "inside": { "kind": "function_definition", "stop_by": "end" } },
    #|  "transform": { "T": { "substring": { "source": "$X", "start_char": 1, "end_char": 3 } } },
    #|  "fixpoint": { "max_iterations": 3, "max_growth_ratio": 1.5, "enforce_syntax_guard": false, "enable_incremental": true },
    #|  "fix": { "template": "$T" }
    #|}
  let cfg = parse_ok(text)
  assert_eq(cfg.language, @cst.LangId::Python)
  assert_eq(cfg.fix, Some("$T"))
  match cfg.rule {
    All(nodes) =>
      match nodes[1] {
        Inside(rel) => assert_true(rel.stop_by is End)
        _ => abort("expected inside")
      }
    _ => abort("expected All")
  }
  match cfg.transform["T"] {
    Substring(start_char~, end_char~, ..) => {
      assert_eq(start_char, Some(1))
      assert_eq(end_char, Some(3))
    }
    _ => abort("expected substring")
  }
  match cfg.fixpoint {
    Some(fp) => {
      assert_eq(fp.max_iterations, Some(3))
      assert_eq(fp.max_growth_ratio, Some(1.5))
      assert_eq(fp.enforce_syntax_guard, Some(false))
      assert_eq(fp.enable_incremental, Some(true))
    }
    None => abort("expected fixpoint")
  }
}

///|
test "single-key rule keeps its atomic shape" {
  let text = "{ \"id\": \"r\", \"language\": \"rust\", \"rule\": { \"regex\": \"foo\\\\(\" } }"
  let cfg = parse_ok(text)
  match cfg.rule {
    Regex(code) => assert_eq(code, "foo\\(")
    _ => abort("expected regex")
  }
}

///|
test "string shorthand and stopBy until" {
  let text =
    #|{
    #|  "id": "r", "language": "ts",
    #|  "rule": {
    #|    "pattern": "foo($A)",
    #|    "inside": { "has": { "kind": "identifier" }, "stopBy": { "kind": "program" } }
    #|  }
    #|}
  let cfg = parse_ok(text)
  match cfg.rule {
    All(nodes) =>
      match nodes[1] {
        Inside(rel) =>
          match rel.stop_by {
            Until(boundary) =>
              match boundary {
                Kind(name) => assert_eq(name, "program")
                _ => abort("expected kind boundary")
              }
            _ => abort("expected until")
          }
        _ => abort("expected inside")
      }
    _ => abort("expected All")
  }
}

///|
test "reserved v0.2 fields raise UnsupportedInV01" {
  let cases : Array[(String, String)] = [
    (
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"nthChild\": 2 } }", "nthChild",
    ),
    (
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"kind\": \"x\" }, \"rewriters\": [] }",
      "rewriters",
    ),
    (
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"kind\": \"x\" }, \"transform\": { \"T\": { \"convert\": { \"toCase\": \"camel\" } } } }",
      "transform.convert",
    ),
    (
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"kind\": \"x\" }, \"transform\": { \"T\": { \"replace\": { \"source\": \"$X\", \"regex\": \"a\", \"by\": \"b\" }, \"rewrite\": [] } } }",
      "transform.rewrite",
    ),
    (
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"kind\": \"x\" }, \"fix\": { \"template\": \"a\", \"expandStart\": true } }",
      "fix.expandStart",
    ),
    (
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"kind\": \"x\" }, \"fix\": { \"template\": \"a\", \"expandEnd\": true } }",
      "fix.expandEnd",
    ),
  ]
  for entry in cases {
    let (text, field) = entry
    match parse_err(text) {
      UnsupportedInV01(got) => assert_eq(got, field)
      other => abort("expected UnsupportedInV01, got " + Show::to_string(other))
    }
  }
}

///|
test "fix object with only a template is accepted" {
  let cfg = parse_ok(
    "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"kind\": \"x\" }, \"fix\": { \"template\": \"$X\" } }",
  )
  assert_eq(cfg.fix, Some("$X"))
}

///|
test "schema violations are reported clearly" {
  match parse_err("{ \"language\": \"ts\", \"rule\": { \"kind\": \"x\" } }") {
    InvalidRuleSchema(detail) => assert_true(detail.contains("id"))
    other => abort("expected InvalidRuleSchema, got " + Show::to_string(other))
  }
  match
    parse_err(
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"kind\": \"x\" }, \"unknown\": 1 }",
    ) {
    InvalidRuleSchema(detail) => assert_true(detail.contains("unknown"))
    _ => abort("expected InvalidRuleSchema")
  }
  match
    parse_err(
      "{ \"id\": \"r\", \"language\": \"ts\", \"rule\": { \"pattern\": { \"context\": \"x\" } } }",
    ) {
    InvalidRuleSchema(detail) => assert_true(detail.contains("code"))
    _ => abort("expected InvalidRuleSchema")
  }
  match parse_err("not json") {
    InvalidRuleSchema(detail) => assert_true(detail.contains("JSON"))
    _ => abort("expected InvalidRuleSchema")
  }
}

///|
test "JSON round-trip preserves rule structure" {
  let text =
    #|{
    #|  "id": "round", "language": "py", "severity": "warning",
    #|  "message": "m", "rule": {
    #|    "all": [
    #|      { "pattern": "f($$$ARGS)" },
    #|      { "any": [{ "kind": "call" }, { "regex": "x" }] },
    #|      { "has": { "kind": "identifier", "stopBy": "neighbor" } }
    #|    ]
    #|  }
    #|}
  let cfg = parse_ok(text)
  let json = cfg.to_json()
  let again = @rule.RuleConfig::from_json(json) catch {
    e => abort("round-trip failed: " + Show::to_string(e))
  }
  assert_eq(again.id, "round")
  assert_eq(again.language, @cst.LangId::Python)
  let s1 = cfg.to_json_string()
  let s2 = again.to_json_string()
  assert_eq(s1, s2)
}
