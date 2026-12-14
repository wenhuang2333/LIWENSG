///|
/// Coverage for `Severity`: every variant name round-trips through
/// `from_name`, `name` and `Show`.
test "coverage: Severity names, aliases and Show" {
  let cases : Array[(@rule.Severity, String)] = [
    (@rule.Severity::Error, "error"),
    (@rule.Severity::Warning, "warning"),
    (@rule.Severity::Info, "info"),
    (@rule.Severity::Hint, "hint"),
    (@rule.Severity::Off, "off"),
  ]
  for pair in cases {
    let (sev, name) = pair
    assert_eq(sev.name(), name)
    assert_eq(@rule.Severity::from_name(name), Some(sev))
    assert_eq(Show::to_string(sev), name)
  }
  // Case-insensitive aliases.
  assert_eq(@rule.Severity::from_name("WARN"), Some(@rule.Severity::Warning))
  assert_eq(@rule.Severity::from_name("Error"), Some(@rule.Severity::Error))
  assert_eq(@rule.Severity::from_name("bogus"), None)
}

///|
/// Coverage for `MatchStrictness`: every variant plus `default` / `sig`
/// aliases and unknown input.
test "coverage: MatchStrictness names, aliases and Show" {
  let cases : Array[(@rule.MatchStrictness, String)] = [
    (@rule.MatchStrictness::Cst, "cst"),
    (@rule.MatchStrictness::Smart, "smart"),
    (@rule.MatchStrictness::Ast, "ast"),
    (@rule.MatchStrictness::Relaxed, "relaxed"),
    (@rule.MatchStrictness::Signature, "signature"),
  ]
  for pair in cases {
    let (s, name) = pair
    assert_eq(s.name(), name)
    assert_eq(@rule.MatchStrictness::from_name(name), Some(s))
    assert_eq(Show::to_string(s), name)
  }
  assert_eq(
    @rule.MatchStrictness::from_name("DEFAULT"),
    Some(@rule.MatchStrictness::Smart),
  )
  assert_eq(
    @rule.MatchStrictness::from_name("sig"),
    Some(@rule.MatchStrictness::Signature),
  )
  assert_eq(@rule.MatchStrictness::from_name("nope"), None)
}

///|
/// Coverage for `PatternSpec::new` / `simple` and every `RuleNode`
/// constructor helper.
test "coverage: PatternSpec and RuleNode helpers" {
  let simple = @rule.PatternSpec::simple("$A")
  assert_eq(simple.code, "$A")
  assert_eq(simple.context, None)
  assert_eq(simple.selector, None)
  assert_eq(simple.strictness, @rule.MatchStrictness::Smart)
  assert_eq(simple.expando_char, None)
  let full = @rule.PatternSpec::new(
    "$B",
    context="fn $B { $$$$ }",
    selector=".body",
    strictness=@rule.MatchStrictness::Ast,
    expando_char='$',
  )
  assert_eq(full.context, Some("fn $B { $$$$ }"))
  assert_eq(full.selector, Some(".body"))
  assert_eq(full.strictness, @rule.MatchStrictness::Ast)
  assert_eq(full.expando_char, Some('$'))
  assert_eq(@rule.PatternSpec::new("$C").context, None)

  let atom = @rule.RuleNode::pattern("$X")
  assert_true(atom is Pattern(_))
  assert_true(@rule.RuleNode::kind("ident") is Kind("ident"))
  assert_true(@rule.RuleNode::not(atom) is Not(_))
  assert_true(@rule.RuleNode::all([atom]) is All(_))
  assert_true(@rule.RuleNode::any([atom]) is Any(_))

  match @rule.RuleNode::inside(atom, stop_by=@rule.StopBy::End) {
    Inside(spec) => {
      assert_eq(spec.field, None)
      assert_true(spec.stop_by is End)
    }
    _ => abort("expected Inside")
  }
  match @rule.RuleNode::has(atom) {
    Has(spec) => {
      assert_eq(spec.field, None)
      assert_true(spec.stop_by is Neighbor)
    }
    _ => abort("expected Has")
  }
  assert_true(@rule.RuleNode::follows(atom) is Follows(_))
  assert_true(@rule.RuleNode::precedes(atom) is Precedes(_))
}

///|
/// Coverage for `FixpointPolicy::default`, `RuleConfig::new`, and
/// `TransformOp` construction.
test "coverage: default policy and minimal rule config" {
  let fp = @rule.FixpointPolicy::default()
  assert_eq(fp.enabled, None)
  assert_eq(fp.max_iterations, None)
  assert_eq(fp.max_growth_ratio, None)
  assert_eq(fp.enforce_syntax_guard, None)
  assert_eq(fp.enable_incremental, None)

  let cfg = @rule.RuleConfig::new(
    "r1",
    @cst.LangId::MoonBit,
    @rule.RuleNode::kind("fn_decl"),
  )
  assert_eq(cfg.id, "r1")
  assert_eq(cfg.language, @cst.LangId::MoonBit)
  assert_eq(cfg.severity, @rule.Severity::Warning)
  assert_eq(cfg.message, "")
  assert_eq(cfg.note, None)
  assert_eq(cfg.url, None)
  assert_true(cfg.files.is_empty())
  assert_true(cfg.ignores.is_empty())
  assert_true(cfg.utils.is_empty())
  assert_true(cfg.constraints.is_empty())
  assert_true(cfg.transform.is_empty())
  assert_eq(cfg.fix, None)
  assert_eq(cfg.fixpoint, None)

  let sub = @rule.TransformOp::Substring(
    source="$A",
    start_char=Some(1),
    end_char=None,
  )
  match sub {
    Substring(source~, start_char~, end_char~) => {
      assert_eq(source, "$A")
      assert_eq(start_char, Some(1))
      assert_eq(end_char, None)
    }
    _ => abort("expected Substring")
  }
  let rep = @rule.TransformOp::Replace(
    source="$A",
    regex="^0+",
    by="",
    replace_all=true,
  )
  match rep {
    Replace(source~, regex~, by~, replace_all~) => {
      assert_eq(source, "$A")
      assert_eq(regex, "^0+")
      assert_eq(by, "")
      assert_true(replace_all)
    }
    _ => abort("expected Replace")
  }
}

///|
/// Coverage for the `Show` impl of `RuleError`.
test "coverage: RuleError Show for every variant" {
  let errors : Array[@rule.RuleError] = [
    @rule.RuleError::InvalidRuleSchema("missing id"),
    @rule.RuleError::UnknownUtilRule("util"),
    @rule.RuleError::CyclicUtilDependency(["a", "b"]),
    @rule.RuleError::UnsupportedInV01("nthChild"),
    @rule.RuleError::InvalidRegex("(unclosed"),
  ]
  let rendered : Array[String] = errors.map(fn(e) { Show::to_string(e) })
  assert_eq(rendered[0], "invalid rule schema: missing id")
  assert_eq(rendered[1], "unknown util rule: util")
  assert_eq(rendered[2], "cyclic util dependency: a -> b")
  assert_eq(rendered[3], "field \"nthChild\" is reserved for v0.2")
  assert_eq(rendered[4], "invalid regex: (unclosed")
}
