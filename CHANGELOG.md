# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project adheres to [Semantic Versioning](https://semver.org/).

## [0.1.0] — 2026-12-14

First public hackathon release of Re-anchored LIWENSG.

### Added

- **Zero-dependency kernel** `zhanshishan/liwensg_core` (CST arena, XXH64,
  rule AST, matcher, rewriter, transaction layer, unified diff, engine facade)
  running on `native`, `wasm`, `wasm-gc` and `js`.
- **Two frontends**: MoonBit (`untyped_cst` lowering with synthetic-metadata
  filtering) and Tree-sitter (`TypeScript`/TSX, Python, Rust, JavaScript, JSON).
- **Tier 1 syntax conservation** with delta-debugging bisection and
  `final_errors <= baseline_errors` monotonicity.
- **Tier 2 type conservation** through the `SemanticOracle` SPI and the built-in
  `MoonCheckOracle`, including baseline line projection and diagnostic
  back-projection.
- **Incremental fixpoint** via `Tree::edit` + `changed_ranges`, plus a
  fast path that uses the incremental reparse as the syntax probe.
- **Interval containment forest** for one-round nested rewrites, empty-multi
  delimiter cleanup and indentation-preserving templates.
- **Transaction layer**: `PatchCertificate`, byte-exact `ReverseByteHunk`
  rollback, multi-file optimistic locking and path sandboxing.
- **5-command CLI**: `rewrite`, `rollback`, `scan`, `test`, `dump`, with
  pretty/diff/JSON/SARIF 2.1.0/GitHub output.
- **5-tool MCP server** over JSON-RPC 2.0 stdio: `sg_dump_cst`, `sg_search`,
  `sg_tx_preview`, `sg_tx_commit`, `sg_tx_rollback`.
- **Static browser Playground** (Wasm/JS) with six one-click presets.
- **16 zero-collision MoonBit 1.0 migration rules** and polyglot starters.
- **Verification suite**: 5 QuickCheck mathematical invariants (200+ samples
  each), 25 curated `ast-grep` differential cases, 7 reproducible `@bench`
  suites, multi-backend CI and executable `README.mbt.md` doctests.

### Verified

- `moon fmt --check`, `moon info`, `moon check --deny-warn --target all` and
  `moon test --target native --deny-warn` are green.
- `moon -C modules/core publish --dry-run` succeeds.
- Benchmarks: 14.1× indexed pruning, 0.277 ms 50-arg backtrack bomb,
  3.58× incremental fixpoint with bit-exact output, and 85.36% pure core line
  coverage. See [`benchmarks-report.md`](benchmarks-report.md).

[0.1.0]: https://github.com/wenhuang2333/LIWENSG/releases/tag/v0.1.0
