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
// Bench 3 — memoized unification trail against the variadic backtrack bomb
// `f($$$A, $$$B, $$$C, 999)` on 30 and 50 non-matching arguments.
//
// Expected shape: the failure-memoized unifier stays polynomial and returns an
// empty result well under 5 ms even at n = 50.
// ---------------------------------------------------------------------------

///|
fn bench_bomb_source(arguments : Int32) -> String {
  let builder = StringBuilder()
  builder.write_string("const r = f(")
  for i in 0..<arguments {
    if i > 0 {
      builder.write_string(", ")
    }
    builder.write_string((i + 1).to_string())
  }
  builder.write_string(");\n")
  builder.to_string()
}

///|
fn bench_bomb_rule(engine : @engine.Engine) -> @matcher.CompiledRule {
  engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="f($$$A, $$$B, $$$C, 999)",
  ) catch {
    _ => abort("compile bomb pattern")
  }
}

///|
test "Bench 3: memoized trail on a 30-argument backtrack bomb" (it : @bench.T) {
  let engine = @engine.Engine::new()
  engine.register_frontend(
    @lang_ts.TypeScriptFrontend::new() catch {
      _ => abort("ts frontend")
    },
  )
  let rule = bench_bomb_rule(engine)
  let tree = engine.parse(
    lang=@cst.LangId::TypeScript,
    source=@utf8.encode(bench_bomb_source(30)),
  ) catch {
    _ => abort("parse")
  }
  assert_eq(@matcher.match_all_rules(tree, [rule]).length(), 0)
  it.bench(
    name="bomb-n30",
    fn() {
      let hits = @matcher.match_all_rules(tree, [rule])
      it.keep(hits)
    },
    count=200,
  )
}

///|
test "Bench 3: memoized trail on a 50-argument backtrack bomb" (it : @bench.T) {
  let engine = @engine.Engine::new()
  engine.register_frontend(
    @lang_ts.TypeScriptFrontend::new() catch {
      _ => abort("ts frontend")
    },
  )
  let rule = bench_bomb_rule(engine)
  let tree = engine.parse(
    lang=@cst.LangId::TypeScript,
    source=@utf8.encode(bench_bomb_source(50)),
  ) catch {
    _ => abort("parse")
  }
  assert_eq(@matcher.match_all_rules(tree, [rule]).length(), 0)
  it.bench(
    name="bomb-n50",
    fn() {
      let hits = @matcher.match_all_rules(tree, [rule])
      it.keep(hits)
    },
    count=200,
  )
}
