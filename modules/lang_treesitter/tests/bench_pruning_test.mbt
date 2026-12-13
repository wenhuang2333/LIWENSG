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
// Bench 2 — indexed + Bloom + Euler pruning vs a brute-force DFS.
//
// The rule combines `kind` + `has` + `inside` over a ~1,500-line TypeScript
// file. Both paths are proven to return the same match count before timing.
// ---------------------------------------------------------------------------

///|
fn bench_prune_source(functions : Int32) -> String {
  let builder = StringBuilder()
  for i in 0..<functions {
    let name = "fn" + i.to_string()
    builder.write_string("export function ")
    builder.write_string(name)
    builder.write_string("(a: number): number {\n  const x = helper(a, ")
    builder.write_string(i.to_string())
    builder.write_string(");\n  console.log(x, ")
    builder.write_string(i.to_string())
    builder.write_string(");\n  return x;\n}\n\n")
  }
  builder.to_string()
}

///|
test "Bench 2: pruning speedup on a 1,500-line TypeScript file" (it : @bench.T) {
  let engine = @engine.Engine::new()
  engine.register_frontend(
    @lang_ts.TypeScriptFrontend::new() catch {
      _ => abort("ts frontend")
    },
  )
  let source = bench_prune_source(250)
  let tree = engine.parse(
    lang=@cst.LangId::TypeScript,
    source=@utf8.encode(source),
  ) catch {
    _ => abort("parse")
  }
  let cfg = @rule.RuleConfig::new(
    "prune-bench",
    @cst.LangId::TypeScript,
    @rule.RuleNode::all([
      @rule.RuleNode::kind("return_statement"),
      @rule.RuleNode::Has({
        rule: @rule.RuleNode::kind("identifier"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
      @rule.RuleNode::Inside({
        rule: @rule.RuleNode::kind("function_declaration"),
        stop_by: @rule.StopBy::End,
        field: None,
      }),
    ]),
  )
  let rule = engine.compile_rule(cfg) catch { _ => abort("compile") }
  let indexed = @matcher.match_all_rules(tree, [rule])
  let brute = @matcher.search_bruteforce(tree, [rule])
  assert_eq(indexed.length(), brute.length())
  assert_eq(indexed.length(), 250)
  it.bench(
    name="indexed-bloom-euler",
    fn() {
      let hits = @matcher.match_all_rules(tree, [rule])
      it.keep(hits)
    },
    count=100,
  )
  it.bench(
    name="bruteforce-dfs",
    fn() {
      let hits = @matcher.search_bruteforce(tree, [rule])
      it.keep(hits)
    },
    count=5,
  )
}
