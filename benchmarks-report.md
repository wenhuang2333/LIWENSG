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
| TypeScript | `tests/bench_lowering_test.mbt` | 67,580 (66.0 KiB) | 3,600 | 20,420,000 | **3.31** |
| Python | `tests/bench_lowering_test.mbt` | 38,780 (37.9 KiB) | 3,000 | 13,680,000 | **2.83** |
| Rust | `tests/bench_lowering_test.mbt` | 54,380 (53.1 KiB) | 3,600 | 15,160,000 | **3.59** |
| MoonBit | `bench_parse_test.mbt` | 50,780 (49.6 KiB) | 3,600 | 24,740,000 | **2.05** |

Raw harness output:

```text
ts-lowering       20.42 ms ±  82.42 µs   20.30 ms … 20.58 ms   in 10 × 5 runs
python-lowering   13.68 ms ±  81.91 µs   13.59 ms … 13.85 ms   in 10 × 8 runs
rust-lowering     15.16 ms ± 274.62 µs   15.02 ms … 15.91 ms   in 10 × 7 runs
moonbit-lowering  24.74 ms ±  74.36 µs   24.64 ms … 24.84 ms   in 10 × 5 runs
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
| Indexed (`match_all_rules`) | **46.92 µs** | 100 × 2,120 |
| Brute force (`search_bruteforce`) | **675.84 µs** | 5 × 148 |

Raw:

```text
indexed-bloom-euler   46.92 µs ± 523.00 ns   46.35 µs …  48.36 µs   in 100 × 2120 runs
bruteforce-dfs       675.84 µs ±  11.55 µs  660.31 µs … 684.83 µs  in 5 × 148 runs
```

**Measured speedup: 14.4×.**

---

## Bench 3 — Memoized trail vs variadic backtrack bomb

Pattern `f($$$A, $$$B, $$$C, 999)` against `f(1, 2, …, n)`; no argument equals
`999`, so the unifier must exhaust every split.

| Case | Mean | Runs | Target |
| --- | ---: | ---: | --- |
| n = 30 | **107.22 µs** | 200 × 928 | < 5 ms |
| n = 50 | **280.89 µs** | 200 × 357 | < 5 ms |

Raw:

```text
bomb-n30  107.22 µs ± 570.01 ns   106.34 µs … 108.42 µs  in 200 × 928 runs
bomb-n50  280.89 µs ±   1.22 µs   279.01 µs … 283.22 µs  in 200 × 357 runs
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
| 1-round forest (100 edits) | **73.35 µs** | 50 × 1,379 |
| 5 × reparse | **103.35 µs** | 20 × 969 |

Raw:

```text
forest-1-round-100-edits     73.35 µs ±   1.65 µs    72.51 µs …  79.60 µs  in 50 × 1379 runs
reparse-5-rounds-100-edits  103.35 µs ± 219.15 ns   102.98 µs … 103.64 µs  in 20 ×  969 runs
```

**Measured reduction: 29.0 %** (1.41× faster). This is below the ≥60 %
aspirational target because the toy `RwMock` parse is very cheap relative to the
fixed composition bookkeeping.

---

## Bench 5 — Tier 1 delta-debugging bisection overhead

K = 100 injected patches, b deliberately bad (`(!bad)` introduces an ERROR
node). Parse counts are asserted in the benchmark before timing.

| Bad patches | Mean | Parse count | Bound |
| --- | ---: | ---: | --- |
| b = 0 | **25.42 µs** | 1 | 0 probes + 1 whole-batch check |
| b = 1 | **129.61 µs** | 12 | ≤ 14 |
| b = 3 | **147.79 µs** | 14 | ≤ 26 |

Raw:

```text
bisect-k100-b0   25.42 µs ± 162.74 ns    25.23 µs …  25.79 µs  in 20 × 3878 runs
bisect-k100-b1  129.61 µs ±   1.23 µs   127.94 µs … 131.44 µs  in 20 ×  759 runs
bisect-k100-b3  147.79 µs ±   1.01 µs   146.44 µs … 149.74 µs  in 20 ×  675 runs
```

The b = 1 and b = 3 parse counts satisfy the documented delta-debugging bounds.

---

## Bench 6 — Incremental fixpoint vs full fixpoint

~3,000-line TypeScript file; a three-round local cascade
(`$A + $B → add(...) → sum(...) → total(...)`) is concentrated in the first 20
functions, the rest of the file is untouched. Byte-identical output, identical
iteration count and identical rejection count are asserted before timing.

| Strategy | Mean | Runs |
| --- | ---: | ---: |
| Incremental (`Tree::edit` + `changed_ranges`) | **41.56 ms** | 20 × 3 |
| Full reparse (`enable_incremental: false`) | **56.27 ms** | 20 × 2 |

Raw:

```text
incremental-fixpoint  41.56 ms ± 105.80 µs   41.41 ms … 41.76 ms  in 20 × 3 runs
full-fixpoint         56.27 ms ± 161.14 µs   55.97 ms … 56.53 ms  in 20 × 2 runs
```

**Measured speedup: 1.35×**, with bit-exact output. This is below the ≥3×
aspirational target. The dominant remaining cost is the full CST **lowering**
pass (`lower_ts_tree`) that both paths perform every round; only the
tree-sitter parse and the scoped re-match benefit from `Tree::edit`
(`changed_ranges`). Localized incremental lowering is the next optimization.

---

## Summary

| Suite | Measured result |
| --- | --- |
| Bench 1 lowering | 2.05 – 3.59 MB/s (full parse + CST lowering) |
| Bench 2 pruning | **14.4×** over brute force |
| Bench 3 memoized bomb | 107.2 µs @ n=30, 280.9 µs @ n=50 (< 5 ms) |
| Bench 4 interval forest | **29.0 %** reduction vs 5 reparses |
| Bench 5 Tier 1 bisect | 1 / 12 / 14 parses for b = 0 / 1 / 3 |
| Bench 6 incremental fixpoint | **1.35×** speedup, bit-exact output |
