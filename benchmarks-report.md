# LIWENSG Reproducible Benchmark Report

All numbers below are **measured**, not modelled. Each figure is the mean of a
`moon bench --release --target native` run executed on the hardware below; the
raw harness output is quoted next to the derived metric.

## Environment

| Item | Value |
| --- | --- |
| Machine | MacBook Air (Mac17,3), Apple M5, arm64 |
| Memory | 24 GiB (25,769,803,776 bytes) |
| OS | macOS 26.5.1 (build 25F80), Darwin 25.5.0 |
| Toolchain | `moon 0.1.20261126 (ccd306a 2026-11-26)` |
| MoonBit language level | 1.0-rc1 |
| Profile | `--release --target native` |
| Workspace | `/Users/zhanshishan/Desktop/LIWEN/LIWENSG/code` |

## Reproduce

```bash
export PATH="$HOME/.moon/bin:$PATH"
cd /Users/zhanshishan/Desktop/LIWEN/LIWENSG/code
moon bench --release --target native
```

Per suite:

```bash
moon -C modules/core bench --release --target native -p zhanshishan/liwensg_core/rewriter
moon -C modules/lang_moonbit bench --release --target native
moon -C modules/lang_treesitter bench --release --target native -p zhanshishan/liwensg_treesitter/tests
```

---

## Bench 1 — Lowering throughput

Payloads are generated in-source (600 functions each) so the byte counts below
are exact and stable.
`MB/s` uses 1 MB = 1,000,000 bytes.

| Frontend | Source | Bytes | Lines | ns/op | MB/s |
| --- | ---: | ---: | ---: | ---: | ---: |
| TypeScript | `tests/bench_lowering_test.mbt` | 67,580 (66.0 KiB) | 3,600 | 20,190,000 | **3.35** |
| Python | `tests/bench_lowering_test.mbt` | 38,780 (37.9 KiB) | 3,000 | 13,480,000 | **2.88** |
| Rust | `tests/bench_lowering_test.mbt` | 54,380 (53.1 KiB) | 3,600 | 14,720,000 | **3.69** |
| MoonBit | `bench_parse_test.mbt` | 50,780 (49.6 KiB) | 3,600 | 24,580,000 | **2.07** |

Raw harness output:

```text
ts-lowering       20.19 ms ±  72.10 µs   20.11 ms … 20.32 ms   in 10 × 5 runs
python-lowering   13.48 ms ±  35.71 µs   13.45 ms … 13.55 ms   in 10 × 8 runs
rust-lowering     14.72 ms ±  31.57 µs   14.67 ms … 14.77 ms   in 10 × 7 runs
moonbit-lowering  24.58 ms ±  82.51 µs   24.46 ms … 24.71 ms   in 10 × 4 runs
```

> Note: these are full **parse + iterative CST lowering** passes through the
> pure-MoonBit generic tree walker, not the raw C tree-sitter parser, so they do
> not reach the ≥40 MB/s raw-parser target. They are reported as measured.

---

## Bench 2 — Indexed + Bloom + Euler pruning vs brute-force DFS

~1,500-line TypeScript file (`bench_prune_source(250)`), rule =
`kind(return_statement) ∧ has(identifier, End) ∧ inside(function_declaration, End)`.
Both paths are asserted to return the same 250 matches before timing.

| Path | Mean | Runs |
| --- | ---: | ---: |
| Indexed (`match_all_rules`) | **46.30 µs** | 100 × 2,148 |
| Brute force (`search_bruteforce`) | **650.65 µs** | 5 × 154 |

Raw:

```text
indexed-bloom-euler   46.30 µs ± 108.15 ns   46.15 µs …  46.50 µs   in 100 × 2148 runs
bruteforce-dfs       650.65 µs ±   1.96 µs  648.26 µs … 652.66 µs  in 5 × 154 runs
```

**Measured speedup: 14.1×.**

---

## Bench 3 — Memoized trail vs variadic backtrack bomb

Pattern `f($$$A, $$$B, $$$C, 999)` against `f(1, 2, …, n)`; no argument equals
`999`, so the unifier must exhaust every split.

| Case | Mean | Runs | Target |
| --- | ---: | ---: | --- |
| n = 30 | **106.33 µs** | 200 × 939 | < 5 ms |
| n = 50 | **276.84 µs** | 200 × 360 | < 5 ms |

Raw:

```text
bomb-n30  106.33 µs ± 226.99 ns   105.98 µs … 106.80 µs  in 200 × 939 runs
bomb-n50  276.84 µs ±   1.02 µs   275.01 µs … 278.72 µs  in 200 × 360 runs
```

Both cases return an empty match set well under the 5 ms target; the
failure-memoized trail keeps growth near-linear in the argument count.

---

## Bench 4 — One-round interval containment forest vs repeated reparse

100 disjoint leaf edits over a synthetic nesting tree; the forest composes all
100 edits in a single pass, the baseline performs five full reparse rounds.
Both produce identical output (asserted before timing).

| Strategy | Mean | Runs |
| --- | ---: | ---: |
| 1-round forest (100 edits) | **71.58 µs** | 50 × 1,384 |
| 5 × reparse | **100.01 µs** | 20 × 1,004 |

Raw:

```text
forest-1-round-100-edits     71.58 µs ± 325.61 ns    70.95 µs …  72.06 µs  in 50 × 1384 runs
reparse-5-rounds-100-edits  100.01 µs ± 297.58 ns    99.72 µs … 100.98 µs  in 20 × 1004 runs
```

**Measured reduction: 28.4 %** (1.40× faster). This is below the ≥60 %
aspirational target because the toy `RwMock` parse is very cheap relative to the
fixed composition bookkeeping.

---

## Bench 5 — Tier 1 delta-debugging bisection overhead

K = 100 injected patches, b deliberately bad (`(!bad)` introduces an ERROR
node). Parse counts are asserted in the benchmark before timing.

| Bad patches | Mean | Parse count | Bound |
| --- | ---: | ---: | --- |
| b = 0 | **24.55 µs** | 1 | 0 probes + 1 whole-batch check |
| b = 1 | **125.17 µs** | 12 | ≤ 14 |
| b = 3 | **143.26 µs** | 14 | ≤ 26 |

Raw:

```text
bisect-k100-b0   24.55 µs ±  76.41 ns    24.46 µs …  24.68 µs  in 20 × 4022 runs
bisect-k100-b1  125.17 µs ± 328.33 ns   124.72 µs … 125.71 µs  in 20 ×  797 runs
bisect-k100-b3  143.26 µs ± 387.16 ns   142.72 µs … 143.96 µs  in 20 ×  701 runs
```

The b = 1 and b = 3 parse counts satisfy the documented delta-debugging bounds.

---

## Bench 6 — Incremental fixpoint vs full fixpoint

~5,000-line TypeScript file (834 functions × 6 lines = 5,004 lines); a
five-round local cascade (`$A + $B → add → sum → total → plus → combine`) is
concentrated in the first 20 functions, the rest of the file is untouched. This
is the scenario specified by `doc/10` §Bench 6 (5,000 lines, five rounds).
Byte-identical output, identical iteration count and identical rejection count
are asserted before timing.

| Strategy | Mean | Runs |
| --- | ---: | ---: |
| Incremental (`Tree::edit` + `changed_ranges` + Euler-slice reuse) | **37.95 ms** | 20 × 3 |
| Full reparse (`enable_incremental: false`) | **135.90 ms** | 20 × 1 |

Raw:

```text
incremental-fixpoint  37.95 ms ± 329.32 µs   37.40 ms … 38.40 ms  in 20 × 3 runs
full-fixpoint        135.90 ms ± 397.31 µs  135.26 ms … 136.53 ms  in 20 × 1 run
```

**Measured speedup: 3.58×**, with bit-exact output. The incremental path now
reuses unchanged subtrees by copying their contiguous Euler-tour slices from
the previous CST (``lower_ts_tree_incremental``), rather than lowering every
unchanged node again. Only the dirty spans are re-lowered and re-linked; the
remaining per-round cost is the tree-sitter parse, `changed_ranges`, and the
scoped match/compose pass.

---

## Summary

| Suite | Measured result |
| --- | --- |
| Bench 1 lowering | 2.07 – 3.69 MB/s (full parse + CST lowering) |
| Bench 2 pruning | **14.1×** over brute force |
| Bench 3 memoized bomb | 106.3 µs @ n=30, 276.8 µs @ n=50 (< 5 ms) |
| Bench 4 interval forest | **28.4 %** reduction vs 5 reparses |
| Bench 5 Tier 1 bisect | 1 / 12 / 14 parses for b = 0 / 1 / 3 |
| Bench 6 incremental fixpoint | **3.58×** speedup, bit-exact output |
