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
// Bench 6 — incremental fixpoint (`Tree::edit` + `changed_ranges` + Euler-slice
// subtree reuse) vs full fixpoint on a ~5,000-line TypeScript file with a
// five-round local cascade (the scenario specified by doc/10 §Bench 6).
//
// The byte-identical output is asserted before timing.
// ---------------------------------------------------------------------------

///|
fn bench_incremental_source(functions : Int32) -> String {
  let builder = StringBuilder()
  for i in 0..<functions {
    let name = "fn" + i.to_string()
    builder.write_string("export function ")
    builder.write_string(name)
    builder.write_string("(a: number, b: number): number {\n")
    if i < 20 {
      // Concentrated local cascade: only the first 20 functions are rewritten,
      // the remaining ~3,000 lines stay untouched across all rounds.
      builder.write_string(
        "  const x = a + b;\n  const y = x + a;\n  return x + y;\n}\n\n",
      )
    } else {
      builder.write_string("  const x = a;\n  const y = b;\n  return x;\n}\n\n")
    }
  }
  builder.to_string()
}

///|
test "Bench 6: incremental vs full fixpoint on ~5,000 lines" (it : @bench.T) {
  let engine = @engine.Engine::new()
  engine.register_frontend(
    @lang_ts.TypeScriptFrontend::new() catch {
      _ => abort("ts frontend")
    },
  )
  // 834 functions × 6 lines = 5,004 lines; only the first 20 carry the cascade.
  let source = bench_incremental_source(834)
  let bytes = @utf8.encode(source)
  let rule1 = engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="$A + $B",
    rewrite="add($A, $B)",
  ) catch {
    _ => abort("r1")
  }
  let rule2 = engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="add($A, $B)",
    rewrite="sum($A, $B)",
  ) catch {
    _ => abort("r2")
  }
  let rule3 = engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="sum($A, $B)",
    rewrite="total($A, $B)",
  ) catch {
    _ => abort("r3")
  }
  let rule4 = engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="total($A, $B)",
    rewrite="plus($A, $B)",
  ) catch {
    _ => abort("r4")
  }
  let rule5 = engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern="plus($A, $B)",
    rewrite="combine($A, $B)",
  ) catch {
    _ => abort("r5")
  }
  let rules = [rule1, rule2, rule3, rule4, rule5]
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
    source=bytes,
    rules~,
    config=incremental_config,
  ) catch {
    _ => abort("inc")
  }
  let full = engine.rewrite_bytes(
    lang=@cst.LangId::TypeScript,
    source=bytes,
    rules~,
    config=full_config,
  ) catch {
    _ => abort("full")
  }
  assert_eq(inc.output_bytes, full.output_bytes)
  assert_eq(inc.iterations, full.iterations)
  assert_true(inc.used_incremental)
  it.bench(
    name="incremental-fixpoint",
    fn() {
      let out = engine.rewrite_bytes(
        lang=@cst.LangId::TypeScript,
        source=bytes,
        rules~,
        config=incremental_config,
      ) catch {
        _ => abort("inc")
      }
      it.keep(out)
    },
    count=20,
  )
  it.bench(
    name="full-fixpoint",
    fn() {
      let out = engine.rewrite_bytes(
        lang=@cst.LangId::TypeScript,
        source=bytes,
        rules~,
        config=full_config,
      ) catch {
        _ => abort("full")
      }
      it.keep(out)
    },
    count=20,
  )
}
