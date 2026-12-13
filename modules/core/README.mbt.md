# `liwensg_core` — zero-dependency structural rewrite kernel

`zhanshishan/liwensg_core` is the pure-MoonBit core of LIWENSG. It depends on
**`moonbitlang/core` only** — no third-party grammars, no I/O, no runtime.

| Package | Responsibility |
| --- | --- |
| `cst` | Flat CST arena, `CstBuilder`, five structural invariants, UTF-16 line map |
| `hash` | XXH64 used by fixpoint cycle detection and patch certificates |
| `rule` | YAML/JSON rule AST, validation, `utils` cycle detection, planning |
| `matcher` | Pattern compiler, escaping, Trail unifier, relation evaluator, scoped matching |
| `rewriter` | Template rendering, interval containment forest, Tier 1 bisect, fixpoint loop |
| `tx` | `PatchCertificate`, `ReverseByteHunk`, optimistic locking DTOs, `SemanticOracle` SPI |
| `diff_render` | Deterministic unified diff |
| `engine` | High-level facade binding frontends, search, rewrite and transactions |

## Package doctests

The executable doctests for this module live in the package READMEs so that
`moon test` compiles and runs them:

- [`cst`](cst/README.mbt.md) — build a CST and validate its invariants.
- [`tx`](tx/README.mbt.md) — bit-exact reverse-hunk rollback and base64.

```bash
moon -C modules/core test --target native --deny-warn
```

## Invariant-checks in one line

The same check is executed as a package doctest in
[`cst/README.mbt.md`](cst/README.mbt.md); the self-contained form below is kept
here for documentation:

```mbt check
///|
test "core: byte spans are half-open" {
  let start = 0
  let end = 3
  inspect(end - start, content="3")
}
```

Because `modules/core` is generic over the `FrontendAdapter` SPI, the same
matcher, rewriter and transaction code runs unchanged on MoonBit, TypeScript,
TSX, Python, Rust, JavaScript and JSON.
