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
// Bench 4 — interval containment forest (one round) vs repeated reparse.
// Bench 5 — Tier 1 delta-debugging bisection overhead (K = 100, b = 0/1/3).
//
// Both use the toy `RwMock` frontend from `mock_frontend_test.mbt` so the
// measurement isolates the rewriter, never a third-party grammar.
// ---------------------------------------------------------------------------

///|
fn bench_forest_source(leaves : Int32) -> String {
  let builder = StringBuilder()
  builder.write_string("(root")
  for _ in 0..<leaves {
    builder.write_string(" (leaf)")
  }
  builder.write_string(")")
  builder.to_string()
}

///|
fn bench_forest_candidates(
  tree : @cst.CstTree,
) -> Array[@rewriter.CandidateEdit] {
  let out : Array[@rewriter.CandidateEdit] = Array()
  let ids = tree.nodes_of_kind_name("leaf")
  for id in ids {
    out.push(candidate("forest-bench", id, tree.node(id).span(), "Z", Map([])))
  }
  out
}

///|
fn bench_forest_rounds(text : String, rounds : Int32) -> String {
  let mut current = text
  for _ in 0..<rounds {
    let bytes = @utf8.encode(current)
    let tree = rw_parse(current)
    let candidates = bench_forest_candidates(tree)
    let (patches, _) = @rewriter.resolve_and_compose(bytes, tree, candidates)
    current = @utf8.decode_lossy(
      @rewriter.apply_disjoint_patches(bytes, patches),
    )
  }
  current
}

///|
test "Bench 4: one-round interval forest vs five reparses" (it : @bench.T) {
  let text = bench_forest_source(100)
  let one_round = bench_forest_rounds(text, 1)
  let five_rounds = bench_forest_rounds(text, 5)
  assert_eq(one_round, five_rounds)
  it.bench(
    name="forest-1-round-100-edits",
    fn() {
      let result = bench_forest_rounds(text, 1)
      it.keep(result)
    },
    count=50,
  )
  it.bench(
    name="reparse-5-rounds-100-edits",
    fn() {
      let result = bench_forest_rounds(text, 5)
      it.keep(result)
    },
    count=20,
  )
}

///|
fn bench_bisect_patches(
  tree : @cst.CstTree,
  bad : Int32,
) -> Array[@rewriter.TextPatch] {
  let out : Array[@rewriter.TextPatch] = Array()
  let ids = tree.nodes_of_kind_name("leaf")
  let mut index = 0
  for id in ids {
    let span = tree.node(id).span()
    let replacement = if index < bad { "(!bad)" } else { "(leaf)" }
    out.push(
      rw_patch("b" + index.to_string(), span.start, span.end, replacement),
    )
    index = index + 1
  }
  out
}

///|
fn bench_bisect_run(
  text : String,
  bad : Int32,
) -> (@rewriter.Tier1BisectResult, Int32) {
  let bytes = @utf8.encode(text)
  let tree = rw_parse(text)
  let patches = bench_bisect_patches(tree, bad)
  let result = @rewriter.bisect_safe_edits(
    RwMock::new(),
    bytes,
    tree,
    patches,
    0,
    64,
    assume_unsafe=bad > 0,
  )
  (result, patches.length())
}

///|
test "Bench 5: Tier 1 bisection with K=100 and b bad patches" (it : @bench.T) {
  let text = bench_forest_source(100)
  for bad in [0, 1, 3] {
    let (result, total) = bench_bisect_run(text, bad)
    assert_eq(result.accepted.length() + result.rejected.length(), total)
    assert_eq(result.accepted.length(), 100 - bad)
    if bad == 0 {
      assert_eq(result.parse_count, 1)
    } else if bad == 1 {
      assert_true(result.parse_count <= 14)
    } else {
      assert_true(result.parse_count <= 26)
    }
    let label = if bad == 0 {
      "bisect-k100-b0"
    } else if bad == 1 {
      "bisect-k100-b1"
    } else {
      "bisect-k100-b3"
    }
    it.bench(
      name=label,
      fn() {
        let (again, _) = bench_bisect_run(text, bad)
        it.keep(again)
      },
      count=20,
    )
  }
}
