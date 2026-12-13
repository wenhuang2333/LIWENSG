///|
fn catch_yaml_error(body : () -> Unit raise YamlRuleError) -> String {
  try {
    body()
    ""
  } catch {
    err => Show::to_string(err)
  }
}

///|
test "basic yaml rule with block scalar" {
  let text =
    "id: no-console\n" +
    "language: typescript\n" +
    "severity: warning\n" +
    "message: Avoid console.log\n" +
    "rule:\n" +
    "  pattern: |\n" +
    "    console.log($$$ARGS)\n"
  let cfg = parse_rule_yaml(text)
  assert_eq(cfg.id, "no-console")
  assert_eq(cfg.language.name(), "typescript")
  assert_eq(cfg.severity, @rule.Severity::Warning)
  assert_eq(cfg.message, "Avoid console.log")
  match cfg.rule {
    @rule.RuleNode::Pattern(spec) => {
      assert_true(spec.code.contains("console.log($$$ARGS)"))
    }
    _ => abort("expected a pattern rule")
  }
}

///|
test "folded block scalar and aliases" {
  let text =
    "id: folded\n" +
    "language: python\n" +
    "message: >\n" +
    "  line one\n" +
    "  line two\n" +
    "rule:\n" +
    "  pattern: old($A)\n" +
    "  inside:\n" +
    "    kind: function_definition\n" +
    "    stopBy: end\n"
  let cfg = parse_rule_yaml(text)
  assert_eq(cfg.message, "line one line two\n")
  match cfg.rule {
    @rule.RuleNode::All(nodes) => {
      assert_eq(nodes.length(), 2)
      match nodes[1] {
        @rule.RuleNode::Inside(spec) => {
          assert_eq(spec.stop_by, @rule.StopBy::End)
          assert_eq(spec.field, None)
        }
        _ => abort("expected an inside relation")
      }
    }
    _ => abort("expected implicit conjunction")
  }
}

///|
test "snake_case aliases in pattern and relations" {
  let text =
    "id: snake\n" +
    "language: tsx\n" +
    "rule:\n" +
    "  pattern:\n" +
    "    code: <$TAG />\n" +
    "    strictness: relaxed\n" +
    "    expando_char: _\n" +
    "  has:\n" +
    "    field: name\n" +
    "    stop_by: end\n" +
    "    kind: identifier\n"
  let cfg = parse_rule_yaml(text)
  match cfg.rule {
    @rule.RuleNode::All(nodes) => {
      match nodes[0] {
        @rule.RuleNode::Pattern(spec) => {
          assert_eq(spec.strictness, @rule.MatchStrictness::Relaxed)
          assert_eq(spec.expando_char, Some('_'))
        }
        _ => abort("expected pattern")
      }
      match nodes[1] {
        @rule.RuleNode::Has(spec) => {
          assert_eq(spec.stop_by, @rule.StopBy::End)
          assert_eq(spec.field, Some("name"))
        }
        _ => abort("expected has")
      }
    }
    _ => abort("expected conjunction")
  }
}

///|
test "constraints transform and fixpoint" {
  let text =
    "id: rewrite\n" +
    "language: python\n" +
    "rule:\n" +
    "  pattern: old($A)\n" +
    "constraints:\n" +
    "  $A:\n" +
    "    regex: ^[a-z]+$\n" +
    "transform:\n" +
    "  $NEW:\n" +
    "    substring:\n" +
    "      source: $A\n" +
    "      startChar: 1\n" +
    "      endChar: -1\n" +
    "fix: new($NEW)\n" +
    "fixpoint:\n" +
    "  enabled: true\n" +
    "  maxIterations: 5\n" +
    "  maxGrowthRatio: 2.5\n"
  let cfg = parse_rule_yaml(text)
  assert_true(cfg.constraints.contains("A"))
  assert_eq(cfg.transform.length(), 1)
  assert_true(cfg.transform.contains("NEW"))
  assert_eq(cfg.fix, Some("new($NEW)"))
  match cfg.fixpoint {
    Some(fp) => {
      assert_eq(fp.enabled, Some(true))
      assert_eq(fp.max_iterations, Some(5))
      assert_eq(fp.max_growth_ratio, Some(2.5))
    }
    None => abort("expected fixpoint")
  }
}

///|
test "transform replace" {
  let text =
    "id: replace\n" +
    "language: rust\n" +
    "rule:\n" +
    "  pattern: foo($A)\n" +
    "transform:\n" +
    "  X:\n" +
    "    replace:\n" +
    "      source: $A\n" +
    "      regex: 'a(b+)'\n" +
    "      by: 'a-$1'\n" +
    "      replaceAll: true\n"
  let cfg = parse_rule_yaml(text)
  match cfg.transform.get("X") {
    Some(@rule.TransformOp::Replace(source~, regex~, by~, replace_all~)) => {
      assert_eq(source, "$A")
      assert_eq(regex, "a(b+)")
      assert_eq(by, "a-$1")
      assert_eq(replace_all, true)
    }
    _ => abort("expected replace transform")
  }
}

///|
test "multi document stream" {
  let text =
    "---\n" +
    "id: first\n" +
    "language: typescript\n" +
    "rule:\n" +
    "  kind: call_expression\n" +
    "---\n" +
    "# a comment-only document is ignored\n" +
    "---\n" +
    "id: second\n" +
    "language: rust\n" +
    "rule:\n" +
    "  regex: foo\n"
  let rules = parse_rules_yaml(text)
  assert_eq(rules.length(), 2)
  assert_eq(rules[0].id, "first")
  assert_eq(rules[0].language.name(), "typescript")
  assert_eq(rules[1].id, "second")
  assert_eq(rules[1].language.name(), "rust")
  match rules[1].rule {
    @rule.RuleNode::Regex(re) => assert_eq(re, "foo")
    _ => abort("expected regex")
  }
}

///|
test "single document parser rejects multiple docs" {
  let message = catch_yaml_error(fn () raise YamlRuleError {
    let _ = parse_rule_yaml(
      "---\nid: a\nlanguage: ts\nrule:\n  kind: x\n---\nid: b\nlanguage: ts\nrule:\n  kind: y\n",
    )
    ()
  })
  assert_true(message.contains("exactly one"))
}

///|
test "empty stream is rejected" {
  let message = catch_yaml_error(fn () raise YamlRuleError {
    let _ = parse_rule_yaml("# only a comment\n")
    ()
  })
  assert_true(message.contains("no rule document"))
}

///|
test "malformed yaml reports parse error" {
  let message = catch_yaml_error(fn () raise YamlRuleError {
    let _ = parse_rule_yaml("id: [unclosed\n")
    ()
  })
  assert_true(message.contains("yaml parse error"))
}

///|
test "v0.2 fields are rejected" {
  let message = catch_yaml_error(fn () raise YamlRuleError {
    let _ = parse_rule_yaml(
      "id: future\nlanguage: ts\nrewriters: []\nrule:\n  kind: identifier\n",
    )
    ()
  })
  assert_true(message.contains("rewriters"))
  assert_true(message.contains("v0.2"))
}

///|
test "duplicate mapping keys are rejected" {
  let value : @yaml.Yaml = @yaml.Yaml::Map([
    (@yaml.Yaml::String("id"), @yaml.Yaml::String("a")),
    (@yaml.Yaml::String("id"), @yaml.Yaml::String("b")),
  ])
  let message = catch_yaml_error(fn () raise YamlRuleError {
    let _ = yaml_to_json(value)
    ()
  })
  assert_true(message.contains("duplicate mapping key"))
}

///|
test "yaml anchors and aliases resolve" {
  let text =
    "id: anchored\n" +
    "language: typescript\n" +
    "rule: &base\n" +
    "  pattern: foo($A)\n" +
    "constraints:\n" +
    "  A:\n" +
    "    kind: identifier\n"
  let cfg = parse_rule_yaml(text)
  assert_eq(cfg.id, "anchored")
  // A YAML anchor on a mapping is transparent after alias resolution.
  let alias_text =
    "id: alias\n" +
    "language: typescript\n" +
    "rule: &r\n" +
    "  kind: identifier\n" +
    "constraints:\n" +
    "  A: *r\n"
  let cfg2 = parse_rule_yaml(alias_text)
  match cfg2.constraints.get("A") {
    Some(@rule.RuleNode::Kind(kind)) => assert_eq(kind, "identifier")
    _ => abort("expected resolved alias kind")
  }
  let _ = cfg
}

///|
test "yaml to json preserves integer representation" {
  let json = rule_yaml_to_json(
    "id: n\nlanguage: ts\nrule:\n  kind: identifier\nfixpoint:\n  maxIterations: 7\n",
  )
  let obj = match json {
    @json.Json::Object(o) => o
    _ => abort("expected object")
  }
  let fp = match obj.get("fixpoint") {
    Some(@json.Json::Object(o)) => o
    _ => abort("expected fixpoint object")
  }
  match fp.get("maxIterations") {
    Some(@json.Json::Number(_, repr~)) => {
      match repr {
        Some(r) => assert_eq(r, "7")
        None => abort("expected integer repr")
      }
    }
    _ => abort("expected number")
  }
}

///|
test "json round trip string" {
  let text =
    "id: round\n" +
    "language: moonbit\n" +
    "rule:\n" +
    "  pattern: $X + $Y\n"
  let out = rule_yaml_to_json_string(text)
  assert_true(out.contains("\"id\""))
  assert_true(out.contains("\"round\""))
  assert_true(out.contains("\"language\""))
}
