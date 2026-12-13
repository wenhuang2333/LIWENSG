///|
fn[T : @cst.FrontendAdapter] parse_fe(fe : T, src : Bytes) -> @cst.CstTree {
  @cst.FrontendAdapter::parse(fe, src) catch {
    err => abort("parse failed: " + Show::to_string(err))
  }
}

///|
fn[T : @cst.FrontendAdapter] compile_fe(
  fe : T,
  id : String,
  rule : @rule.RuleNode,
) -> @matcher.CompiledRule {
  let cfg = @rule.RuleConfig::new(id, @cst.FrontendAdapter::lang_id(fe), rule)
  @matcher.compile_rule(fe, cfg) catch {
    err => abort("compile failed: " + Show::to_string(err))
  }
}

///|
fn matched_nodes(matches : Array[@matcher.RuleMatch]) -> Array[Int32] {
  let out : Array[Int32] = []
  for m in matches {
    out.push(m.node)
  }
  out.sort()
  out
}

///|
fn ts_frontend() -> @lang_ts.TypeScriptFrontend {
  @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
}

///|
test "typescript: call pattern with repeated multi capture" {
  let fe = ts_frontend()
  let tree = parse_fe(
    fe,
    b"const a = console.log(\"x\", 1);\nconsole.log(2);\nconst b = other(3);\n",
  )
  let rule = compile_fe(
    fe,
    "no-console",
    @rule.RuleNode::pattern("console.log($$$ARGS)"),
  )
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 2)
  match matches[0].capture("ARGS") {
    Some(cap) => {
      assert_true(cap.is_multi())
      assert_eq(cap.nodes().length(), 2)
    }
    None => abort("expected ARGS")
  }
}

///|
test "tsx: template literal dollars are escaped correctly" {
  let fe = @lang_ts.TsxFrontend::new() catch {
    _ => abort("TsxFrontend::new")
  }
  let tree = parse_fe(
    fe,
    b"const a = console.log(`hi ${FOO}`);\nconst b = console.log(`bye ${BAR}`);\n",
  )
  let rule = compile_fe(
    fe,
    "template",
    @rule.RuleNode::pattern("console.log(`hi ${FOO}`)"),
  )
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 1)
}

///|
test "python: indented call sites are matched" {
  let fe = @lang_python.PythonFrontend::new() catch {
    _ => abort("PythonFrontend::new")
  }
  let tree = parse_fe(
    fe,
    b"print(\"a\", 1)\n\ndef f():\n    print(2)\n\ndef g():\n    pass\n",
  )
  let rule = compile_fe(
    fe,
    "print-call",
    @rule.RuleNode::pattern("print($$$ARGS)"),
  )
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 2)
}

///|
test "rust: raw string pattern is not confused with metavariables" {
  let fe = @lang_rust.RustFrontend::new() catch {
    _ => abort("RustFrontend::new")
  }
  let tree = parse_fe(
    fe,
    b"fn main() {\n    foo(r#\"a\"#);\n    foo(r#\"b\"#);\n    bar(r#\"a\"#);\n}\n",
  )
  let rule = compile_fe(
    fe,
    "raw",
    @rule.RuleNode::pattern("foo(r#\"a\"#)"),
  )
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 1)
}

///|
test "typescript: relational inside and capture" {
  let fe = ts_frontend()
  let tree = parse_fe(
    fe,
    b"function f() {\n  return alpha;\n}\nconst g = () => {\n  return beta;\n};\n",
  )
  let rule = compile_fe(
    fe,
    "return-in-fn",
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("return $X"),
      @rule.RuleNode::inside(
        @rule.RuleNode::kind("function_declaration"),
        stop_by=@rule.StopBy::End,
      ),
    ]),
  )
  let matches = @matcher.match_all_rules(tree, [rule])
  assert_eq(matches.length(), 1)
  match matches[0].capture("X") {
    Some(@matcher.Capture::Single(_)) => ()
    _ => abort("expected single X capture")
  }
}

///|
test "typescript: root kind pruning equals brute force" {
  let fe = ts_frontend()
  let tree = parse_fe(
    fe,
    b"function f(a) { return a + 1; }\nconst x = f(2);\n",
  )
  let rules = [
    compile_fe(fe, "call", @rule.RuleNode::pattern("f($$$ARGS)")),
    compile_fe(fe, "kind", @rule.RuleNode::kind("return_statement")),
    compile_fe(fe, "regex", @rule.RuleNode::Regex("a *\\+")),
  ]
  let indexed = matched_nodes(@matcher.match_all_rules(tree, rules))
  let brute = matched_nodes(@matcher.search_bruteforce(tree, rules))
  assert_eq(indexed, brute)
}

///|
test "typescript: scoped scan agrees with full scan on dirty region" {
  let fe = ts_frontend()
  let tree = parse_fe(
    fe,
    b"console.log(1);\nconsole.log(2);\nconsole.log(3);\n",
  )
  let rule = compile_fe(fe, "log", @rule.RuleNode::pattern("console.log($$$A)"))
  let all = @matcher.match_all_rules(tree, [rule])
  assert_eq(all.length(), 3)
  // Bytes 17..30 cover the second `console.log(2)` statement only.
  let dirty = [@cst.ByteSpan::new(17, 30)]
  let scoped = @matcher.match_rules_scoped(tree, [rule], dirty)
  assert_eq(scoped.length(), 1)
  assert_eq(scoped[0].node, all[1].node)
}
