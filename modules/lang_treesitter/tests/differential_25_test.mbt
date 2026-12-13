// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// ---------------------------------------------------------------------------
// 25 curated high-density differential cases modelled on ast-grep semantics.
//
// DIF-01 .. DIF-12  relational operators across TypeScript / Python / Rust.
// DIF-13 .. DIF-18  composition, scoping, strictness and `utils` resolution.
// DIF-19 .. DIF-25  cross-language rewrite: variadic reordering, empty-list
//                   cleanup, indentation, nested single-pass and the
//                   incremental-vs-full fixpoint bit-exact equivalence.
// ---------------------------------------------------------------------------

///|
fn dif_ts() -> @engine.Engine {
  let engine = @engine.Engine::new()
  engine.register_frontend(
    @lang_ts.TypeScriptFrontend::new() catch {
      _ => abort("TypeScriptFrontend::new")
    },
  )
  engine
}

///|
fn dif_py() -> @engine.Engine {
  let engine = @engine.Engine::new()
  engine.register_frontend(
    @lang_python.PythonFrontend::new() catch {
      _ => abort("PythonFrontend::new")
    },
  )
  engine
}

///|
fn dif_rs() -> @engine.Engine {
  let engine = @engine.Engine::new()
  engine.register_frontend(
    @lang_rust.RustFrontend::new() catch {
      _ => abort("RustFrontend::new")
    },
  )
  engine
}

///|
fn dif_parse(
  engine : @engine.Engine,
  lang : @cst.LangId,
  source : String,
) -> @cst.CstTree {
  engine.parse(lang~, source=@utf8.encode(source)) catch {
    e => abort("parse failed: " + Show::to_string(e))
  }
}

///|
fn dif_matches(
  engine : @engine.Engine,
  lang : @cst.LangId,
  tree : @cst.CstTree,
  node : @rule.RuleNode,
) -> Array[@matcher.RuleMatch] {
  let cfg = @rule.RuleConfig::new("dif", lang, node)
  let rule = engine.compile_rule(cfg) catch {
    e => abort("compile failed: " + Show::to_string(e))
  }
  @matcher.match_all_rules(tree, [rule])
}

///|
fn dif_count(
  engine : @engine.Engine,
  lang : @cst.LangId,
  tree : @cst.CstTree,
  node : @rule.RuleNode,
) -> Int32 {
  dif_matches(engine, lang, tree, node).length()
}

///|
fn dif_texts(
  engine : @engine.Engine,
  lang : @cst.LangId,
  tree : @cst.CstTree,
  node : @rule.RuleNode,
) -> Array[String] {
  let out : Array[String] = Array()
  for m in dif_matches(engine, lang, tree, node) {
    out.push(m.text(tree))
  }
  out.sort()
  out
}

///|
fn dif_rewrite(
  engine : @engine.Engine,
  lang : @cst.LangId,
  pattern : String,
  rewrite : String,
  source : String,
  max_iterations~ : Int32 = 16,
) -> @rewriter.RewriteOutcome {
  let rule = engine.compile_pattern(lang~, pattern~, rewrite~) catch {
    e => abort("compile pattern failed: " + Show::to_string(e))
  }
  let config : @rewriter.FixpointConfig = {
    ..@rewriter.FixpointConfig::default(),
    max_iterations,
  }
  engine.rewrite_bytes(
    lang~,
    source=@utf8.encode(source),
    rules=[rule],
    config~,
  ) catch {
    e => abort("rewrite failed: " + Show::to_string(e))
  }
}

///|
fn dif_output(outcome : @rewriter.RewriteOutcome) -> String {
  @utf8.decode(outcome.output_bytes[:]) catch {
    _ => abort("output is not valid UTF-8")
  }
}

// ---------------------------------------------------------------------------
// DIF-01 .. DIF-12 — relational operators
// ---------------------------------------------------------------------------

///|
test "DIF-01 ts inside/neighbor honours the field filter" {
  let source = "function foo(a: number, b: number) {\n  const x = a + b;\n  return x;\n}\nconst y = foo(1, 2);\nconst z = foo(3, 4);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let on_value = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($A, $B)"),
      @rule.RuleNode::Inside({
        rule: @rule.RuleNode::kind("variable_declarator"),
        stop_by: @rule.StopBy::Neighbor,
        field: Some("value"),
      }),
    ]),
  )
  let on_name = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($A, $B)"),
      @rule.RuleNode::Inside({
        rule: @rule.RuleNode::kind("variable_declarator"),
        stop_by: @rule.StopBy::Neighbor,
        field: Some("name"),
      }),
    ]),
  )
  assert_eq(on_value, 2)
  assert_eq(on_name, 0)
}

///|
test "DIF-02 ts inside/end walks every ancestor" {
  let source = "function foo(a: number, b: number) {\n  const x = a + b;\n  return x;\n}\nconst y = foo(1, 2);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let binary = @rule.RuleNode::pattern("a + b")
  assert_eq(
    dif_count(
      engine,
      @cst.LangId::TypeScript,
      tree,
      @rule.RuleNode::all([
        binary,
        @rule.RuleNode::Inside({
          rule: @rule.RuleNode::kind("function_declaration"),
          stop_by: @rule.StopBy::End,
          field: None,
        }),
      ]),
    ),
    1,
  )
  assert_eq(
    dif_count(
      engine,
      @cst.LangId::TypeScript,
      tree,
      @rule.RuleNode::all([
        binary,
        @rule.RuleNode::Inside({
          rule: @rule.RuleNode::kind("function_declaration"),
          stop_by: @rule.StopBy::Neighbor,
          field: None,
        }),
      ]),
    ),
    0,
  )
}

///|
test "DIF-03 ts inside/until stops at the boundary" {
  let source = "function outer() {\n  const inner = foo(9, 9);\n  return inner;\n}\nconst a = foo(1, 2);\nconst b = foo(3, 4);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  // Every call is inside `program`; the `until` boundary hides the ones that
  // live inside a function declaration.
  let matches = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($A, $B)"),
      @rule.RuleNode::Inside({
        rule: @rule.RuleNode::kind("program"),
        stop_by: @rule.StopBy::Until(
          @rule.RuleNode::kind("function_declaration"),
        ),
        field: None,
      }),
    ]),
  )
  assert_eq(matches, 2)
}

///|
test "DIF-04 ts has/neighbor honours the field filter" {
  let source = "const y = foo(1, 2);\nconst z = foo(3, 4);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let with_arguments = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($$$ARGS)"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::kind("arguments"),
        stop_by: @rule.StopBy::Neighbor,
        field: Some("arguments"),
      }),
    ]),
  )
  let wrong_field = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($$$ARGS)"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::kind("arguments"),
        stop_by: @rule.StopBy::Neighbor,
        field: Some("function"),
      }),
    ]),
  )
  assert_eq(with_arguments, 2)
  assert_eq(wrong_field, 0)
}

///|
test "DIF-05 ts has/end scans descendants" {
  let source = "function foo() {\n  const x = a + b;\n  return x;\n}\nfunction bar() {\n  return 1;\n}\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::kind("function_declaration"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::pattern("a + b"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  assert_eq(matches, 1)
}

///|
test "DIF-06 ts follows/neighbor sees the previous sibling" {
  let source = "function foo(a: number, b: number) {\n  const x = a + b;\n  return x;\n}\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("return x"),
      @rule.RuleNode::Follows({
        rule: @rule.RuleNode::kind("lexical_declaration"),
        stop_by: @rule.StopBy::Neighbor,
        field: None,
      }),
    ]),
  )
  assert_eq(matches, 1)
}

///|
test "DIF-07 ts precedes/neighbor sees the next sibling" {
  let source = "function foo(a: number, b: number) {\n  const x = a + b;\n  return x;\n}\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_count(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("const x = a + b"),
      @rule.RuleNode::Precedes({
        rule: @rule.RuleNode::pattern("return x"),
        stop_by: @rule.StopBy::Neighbor,
        field: None,
      }),
    ]),
  )
  assert_eq(matches, 1)
}

///|
test "DIF-08 ts follows/end sees any earlier sibling" {
  let source = "function foo(a: number) {\n  const x = a;\n  const y = x;\n  return y;\n}\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_texts(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::kind("lexical_declaration"),
      @rule.RuleNode::Follows({
        rule: @rule.RuleNode::kind("lexical_declaration"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  assert_eq(matches, ["const y = x;"])
}

///|
test "DIF-09 ts precedes/end sees any later sibling" {
  let source = "function foo(a: number) {\n  const x = a;\n  const y = x;\n  return y;\n}\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_texts(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::kind("lexical_declaration"),
      @rule.RuleNode::Precedes({
        rule: @rule.RuleNode::kind("return_statement"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  assert_eq(matches, ["const x = a;", "const y = x;"])
}

///|
test "DIF-10 python inside/end reaches enclosing function" {
  let source = "def foo(a, b):\n    w = foo(5, 6)\n    return w\n\ny = foo(1, 2)\nz = foo(3, 4)\n"
  let engine = dif_py()
  let tree = dif_parse(engine, @cst.LangId::Python, source)
  let matches = dif_count(
    engine,
    @cst.LangId::Python,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($$$ARGS)"),
      @rule.RuleNode::Inside({
        rule: @rule.RuleNode::kind("function_definition"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  assert_eq(matches, 1)
}

///|
test "DIF-11 python has/neighbor field selects the argument list" {
  let source = "y = foo(1, 2)\nz = foo(3, 4)\n"
  let engine = dif_py()
  let tree = dif_parse(engine, @cst.LangId::Python, source)
  assert_eq(
    dif_count(
      engine,
      @cst.LangId::Python,
      tree,
      @rule.RuleNode::all([
        @rule.RuleNode::pattern("foo($$$ARGS)"),
        @rule.RuleNode::Has({
          rule: @rule.RuleNode::kind("argument_list"),
          stop_by: @rule.StopBy::Neighbor,
          field: Some("arguments"),
        }),
      ]),
    ),
    2,
  )
}

///|
test "DIF-12 rust follows and precedes on let statements" {
  let source = "fn main() {\n    let y = foo(1, 2);\n    let z = foo(3, 4);\n}\n"
  let engine = dif_rs()
  let tree = dif_parse(engine, @cst.LangId::Rust, source)
  let has_call = fn(text : String) -> @rule.RuleNode {
    @rule.RuleNode::all([
      @rule.RuleNode::kind("let_declaration"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::pattern(text),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ])
  }
  let follows = dif_count(
    engine,
    @cst.LangId::Rust,
    tree,
    @rule.RuleNode::all([
      has_call("foo(3, 4)"),
      @rule.RuleNode::Follows({
        rule: has_call("foo(1, 2)"),
        stop_by: @rule.StopBy::Neighbor,
        field: None,
      }),
    ]),
  )
  let precedes = dif_count(
    engine,
    @cst.LangId::Rust,
    tree,
    @rule.RuleNode::all([
      has_call("foo(1, 2)"),
      @rule.RuleNode::Precedes({
        rule: has_call("foo(3, 4)"),
        stop_by: @rule.StopBy::Neighbor,
        field: None,
      }),
    ]),
  )
  assert_eq(follows, 1)
  assert_eq(precedes, 1)
}

// ---------------------------------------------------------------------------
// DIF-13 .. DIF-18 — composition, scoping, strictness, utils
// ---------------------------------------------------------------------------

///|
test "DIF-13 ts all reorders a leading not before the positive pattern" {
  let source = "const a = foo(1, 2);\nconst b = bar(3, 4);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_texts(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::Not(@rule.RuleNode::pattern("bar($$$X)")),
      @rule.RuleNode::pattern("foo($A, $B)"),
    ]),
  )
  assert_eq(matches, ["foo(1, 2)"])
}

///|
test "DIF-14 ts not scope isolates its metavariables" {
  let source = "const a = foo(1, 2);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_matches(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($A, $B)"),
      @rule.RuleNode::Not(
        @rule.RuleNode::all([
          @rule.RuleNode::pattern("$Y"),
          @rule.RuleNode::kind("nonexistent_kind"),
        ]),
      ),
    ]),
  )
  assert_eq(matches.length(), 1)
  assert_true(matches[0].capture("Y") is None)
}

///|
test "DIF-15 ts has backtracks over multiple candidates" {
  let source = "const a = foo(1, 2);\nconst b = foo(5, 6);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let high = @rule.RuleNode::all([
    @rule.RuleNode::pattern("$N"),
    @rule.RuleNode::Regex("^[6-9]$"),
  ])
  // Only `foo(5, 6)` contains a literal in 6..9; the first call's candidates
  // (1, 2) must be rejected and the scan must keep going.
  assert_eq(
    dif_count(
      engine,
      @cst.LangId::TypeScript,
      tree,
      @rule.RuleNode::all([
        @rule.RuleNode::pattern("foo($$$ARGS)"),
        @rule.RuleNode::Has({
          rule: high,
          stop_by: @rule.StopBy::End,
          field: None,
        }),
      ]),
    ),
    1,
  )
  // Adding a constraint on the captured `$B` still agrees.
  let cfg = @rule.RuleConfig::new(
    "dif-constraint",
    @cst.LangId::TypeScript,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($A, $$$REST)"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::kind("number"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  let constraints : Map[String, @rule.RuleNode] = Map([])
  constraints.set("A", @rule.RuleNode::kind("number"))
  let rule = engine.compile_rule({ ..cfg, constraints, }) catch {
    e => abort(Show::to_string(e))
  }
  assert_eq(@matcher.match_all_rules(tree, [rule]).length(), 2)
}

///|
test "DIF-16 ts utils resolve through matches" {
  let source = "const a = foo(1, 2);\nconst b = foo(\"x\", \"y\");\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let utils : Map[String, @rule.RuleNode] = Map([])
  utils.set("isNumber", @rule.RuleNode::kind("number"))
  let cfg = @rule.RuleConfig::new(
    "dif-utils",
    @cst.LangId::TypeScript,
    @rule.RuleNode::all([
      @rule.RuleNode::pattern("foo($$$ARGS)"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::Matches("isNumber"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  let rule = engine.compile_rule({ ..cfg, utils, }) catch {
    e => abort(Show::to_string(e))
  }
  assert_eq(@matcher.match_all_rules(tree, [rule]).length(), 1)
}

///|
test "DIF-17 ts five strictness levels differentiate" {
  let source = "const a = foo(1);\nconst b = foo(/* note */ 1);\nconst c = foo(2);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let levels : Array[(@rule.MatchStrictness, Int32)] = [
    (@rule.MatchStrictness::Cst, 1),
    (@rule.MatchStrictness::Smart, 2),
    (@rule.MatchStrictness::Ast, 2),
    (@rule.MatchStrictness::Relaxed, 2),
    (@rule.MatchStrictness::Signature, 3),
  ]
  for entry in levels {
    let (strictness, expected) = entry
    let spec = @rule.PatternSpec::new("foo(1)", strictness~)
    let cfg = @rule.RuleConfig::new(
      "dif-strict",
      @cst.LangId::TypeScript,
      @rule.RuleNode::Pattern(spec),
    )
    let rule = engine.compile_rule(cfg) catch { e => abort(Show::to_string(e)) }
    assert_eq(@matcher.match_all_rules(tree, [rule]).length(), expected)
  }
}

///|
test "DIF-18 ts all/any/not/inside compose" {
  let source = "function f() {\n  const a = foo(1);\n  const b = bar(2);\n}\nconst c = foo(3);\n"
  let engine = dif_ts()
  let tree = dif_parse(engine, @cst.LangId::TypeScript, source)
  let matches = dif_texts(
    engine,
    @cst.LangId::TypeScript,
    tree,
    @rule.RuleNode::all([
      @rule.RuleNode::any([
        @rule.RuleNode::pattern("foo($$$A)"),
        @rule.RuleNode::pattern("bar($$$A)"),
      ]),
      @rule.RuleNode::Not(@rule.RuleNode::pattern("bar($$$A)")),
      @rule.RuleNode::Inside({
        rule: @rule.RuleNode::kind("function_declaration"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  assert_eq(matches, ["foo(1)"])
}

// ---------------------------------------------------------------------------
// DIF-19 .. DIF-25 — rewrite differential cases
// ---------------------------------------------------------------------------

///|
test "DIF-19 ts variadic argument reordering" {
  let engine = dif_ts()
  let outcome = dif_rewrite(
    engine,
    @cst.LangId::TypeScript,
    "foo($A, $$$REST)",
    "foo($$$REST, $A)",
    "const r = foo(1, 2, 3);\n",
    max_iterations=1,
  )
  assert_eq(dif_output(outcome), "const r = foo(2, 3, 1);\n")
}

///|
test "DIF-20 python variadic argument reordering" {
  let engine = dif_py()
  let outcome = dif_rewrite(
    engine,
    @cst.LangId::Python,
    "foo($A, $$$REST)",
    "foo($$$REST, $A)",
    "r = foo(1, 2, 3)\n",
    max_iterations=1,
  )
  assert_eq(dif_output(outcome), "r = foo(2, 3, 1)\n")
}

///|
test "DIF-21 rust variadic argument reordering" {
  let engine = dif_rs()
  let outcome = dif_rewrite(
    engine,
    @cst.LangId::Rust,
    "foo($A, $$$REST)",
    "foo($$$REST, $A)",
    "fn main() {\n    let r = foo(1, 2, 3);\n}\n",
    max_iterations=1,
  )
  assert_eq(dif_output(outcome), "fn main() {\n    let r = foo(2, 3, 1);\n}\n")
}

///|
test "DIF-22 ts empty argument list delimiter cleanup" {
  let engine = dif_ts()
  let outcome = dif_rewrite(
    engine,
    @cst.LangId::TypeScript,
    "f($$$ARGS)",
    "g($$$ARGS, 0)",
    "const a = f();\n",
    max_iterations=1,
  )
  assert_eq(dif_output(outcome), "const a = g(0);\n")
}

///|
test "DIF-23 ts multi-line indentation is preserved" {
  let engine = dif_ts()
  let source = "function demo() {\n  return foo(1, 2);\n}\n"
  let outcome = dif_rewrite(
    engine,
    @cst.LangId::TypeScript,
    "foo($A, $B)",
    "bar($A, $B)",
    source,
    max_iterations=1,
  )
  assert_eq(dif_output(outcome), "function demo() {\n  return bar(1, 2);\n}\n")
}

///|
test "DIF-24 ts nested expression rewrites in a single pass" {
  let engine = dif_ts()
  let outcome = dif_rewrite(
    engine,
    @cst.LangId::TypeScript,
    "$A + $B",
    "add($A, $B)",
    "const x = a + b + c + d;\n",
  )
  assert_eq(dif_output(outcome), "const x = add(add(add(a, b), c), d);\n")
  assert_eq(outcome.iterations, 1)
}

///|
fn dif_big_ts_source(functions : Int32) -> String {
  let builder = StringBuilder()
  for i in 0..<functions {
    let name = "f" + i.to_string()
    builder.write_string("function ")
    builder.write_string(name)
    builder.write_string(
      "(a: number, b: number): number {\n  const sum = a + b;\n  const wrapped = wrap(sum, a);\n  return wrapped;\n}\n\n",
    )
  }
  builder.to_string()
}

///|
test "DIF-25 incremental and full fixpoint agree bit-for-bit on 500+ lines" {
  let engine = dif_ts()
  let source = dif_big_ts_source(90)
  assert_true(source.split("\n").collect().length() > 500)
  let add_rule = engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="$A + $B",
    rewrite="add($A, $B)",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let sum_rule = engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="add($A, $B)",
    rewrite="sum($A, $B)",
  ) catch {
    e => abort(Show::to_string(e))
  }
  let rules = [add_rule, sum_rule]
  let incremental_config : @rewriter.FixpointConfig = {
    ..@rewriter.FixpointConfig::default(),
    max_iterations: 8,
    enable_incremental: true,
  }
  let full_config : @rewriter.FixpointConfig = {
    ..incremental_config,
    enable_incremental: false,
  }
  let inc = engine.rewrite_bytes(
    lang=@cst.LangId::TypeScript,
    source=@utf8.encode(source),
    rules~,
    config=incremental_config,
  ) catch {
    e => abort(Show::to_string(e))
  }
  let full = engine.rewrite_bytes(
    lang=@cst.LangId::TypeScript,
    source=@utf8.encode(source),
    rules~,
    config=full_config,
  ) catch {
    e => abort(Show::to_string(e))
  }
  assert_true(inc.changed)
  assert_eq(inc.output_bytes, full.output_bytes)
  assert_eq(inc.iterations, full.iterations)
  assert_eq(inc.rejected_edits.length(), full.rejected_edits.length())
  assert_true(dif_output(inc).contains("sum(a, b)"))
}
