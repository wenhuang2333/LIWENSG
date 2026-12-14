# LIWENSG

[![CI](https://github.com/wenhuang2333/LIWENSG/actions/workflows/ci.yml/badge.svg)](https://github.com/wenhuang2333/LIWENSG/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

**LIWENSG** is a pure-MoonBit **incremental fixpoint, two-tier conserved
(CST syntax × compiler types) transactional structural-rewriting and codemod
engine** for multi-language repositories and AI coding agents.

> Zero third-party dependencies in the kernel · `Tree::edit` incremental
> fixpoint · delta-debugging syntax self-healing · `moon check` type
> bisection · multi-file `PatchCertificate` rollback · MCP transactional
> editing · zero-install Wasm/JS browser Playground.

- **Runnable example:** [`examples/quickstart`](examples/quickstart/README.md)
- **Zero-dependency kernel:** [`modules/core`](modules/core/README.mbt.md)
- **Live Playground:** <https://wenhuang2333.github.io/LIWENSG/>

---

## Project goal

Structural search tools such as `moongrep` and `LunaShield` are excellent at
**finding** code that should change, but they deliberately stop at a read-only
report: a 38k/52k-line repository can be scanned down to a 0-byte fix. What is
missing is the **safe rewrite layer** between discovery and a mergeable diff.

LIWENSG fills that gap:

```text
  moongrep / LunaShield            LIWENSG                     moongraft
  ─────────────────────           ─────────────────────       ─────────────
  discovery & read-only SAST  ──▶  safe transactional     ──▶  three-way merge
  (38k / 52k LOC, 0-byte fix)      rewrite (2-tier guard)       conflict resolution
```

`moongrep` and `LunaShield` tell you *what* to change. LIWENSG is the missing
**safe rewrite layer** that changes it without breaking syntax or types, and can
roll every byte back.

## Where LIWENSG fits

| Stage | Tool | Guarantee |
| --- | --- | --- |
| Discover | `moongrep`, `LunaShield`, `ast-grep` | read-only findings |
| **Rewrite** | **LIWENSG** | syntax- and type-conserving, byte-exact rollback |
| Merge | `moongraft` | three-way conflict resolution |

## Two-tier conservation

**Tier 1 — syntax.** Every accepted patch batch is re-parsed. If a batch would
add a syntax error, delta-debugging bisection keeps the maximal safe subset.
The final error count is monotonic: `final_errors <= baseline_errors`.

**Tier 2 — types.** With `--type-guard`, the rewritten workspace is checked by
a real compiler oracle (`MoonCheckOracle` by default, or any `SemanticOracle`
such as `tsc` / `cargo check`). Diagnostics are projected back onto the
candidate edits, so a mixed migration rule keeps the valid calls and reverts
only the invalid ones:

```text
rule: mbt-sub-to-exact-view        source: mixed Array::sub + Int::sub

  arr.sub(1, 3)     ✅ kept        Array::sub  has an exact-view form
  n.sub(1)          ⛔ reverted    Int::sub    has no exact-view form
  ───────────────────────────────────────────────────────────────
  result: whole package passes `moon check --deny-warn`
```

Everything that is accepted is recorded in a deterministic
`PatchCertificate` (`liwensg.cert/v1`) carrying per-file before/after hashes,
baseline/final error counts, rejected-edit evidence, a unified diff and
`ReverseByteHunk`s that restore the original bytes exactly.

## Architecture: the 9-module `moon.work`

The nine published modules live under [`modules/`](modules). The runnable
[`examples/quickstart`](examples/quickstart/README.md) is an additional
workspace member of the root [`moon.work`](moon.work).

```text
                         ┌──────────────────────────────┐
                         │  core  (ZERO third-party deps)│
                         │  cst · rule · matcher · rewriter
                         │  tx · diff_render · engine    │
                         └───────┬───────┬───────┬───────┘
                                 │       │       │
              ┌──────────────────┘       │       └──────────────────┐
              ▼                          ▼                          ▼
      lang_moonbit                 lang_treesitter               rule_yaml
      (untyped_cst)                (5 grammars)                  (YAML rules)
              │                          │                          │
              └──────────────┬───────────┴──────────────┬───────────┘
                             ▼                          ▼
                         rulesets                  runtime_native
                    (16 MoonBit 1.0 rules)      (sandbox · TxStore · oracle)
                             │                          │
              ┌──────────────┴───────────┬──────────────┴───────────┐
              ▼                          ▼                          ▼
             cli                        mcp                     wasm_bridge
      (5 commands, SARIF)        (JSON-RPC 2.0 stdio)       (JS/Wasm playground ABI)
```

| Module | mooncakes.io package | Depends on | Role |
| --- | --- | --- | --- |
| `modules/core` | `zhanshishan/liwensg_core` | *nothing* (only `moonbitlang/core`) | CST arena, XXH64, rule AST, matcher, rewriter, transaction layer, diff, engine facade |
| `modules/rule_yaml` | `zhanshishan/liwensg_yaml` | `core`, `bobzhang/yaml` | YAML front-end for `RuleConfig` |
| `modules/lang_moonbit` | `zhanshishan/liwensg_moonbit` | `core`, `moonbitlang/parser` | MoonBit `untyped_cst` frontend |
| `modules/lang_treesitter` | `zhanshishan/liwensg_treesitter` | `core`, `moonbit-community/treesitter` | TypeScript/TSX, Python, Rust, JavaScript, JSON |
| `modules/rulesets` | `zhanshishan/liwensg_rulesets` | `core`, `lang_moonbit` | 16 built-in MoonBit 1.0 rules + polyglot starters |
| `modules/runtime_native` | `zhanshishan/liwensg_native` | `core`, `lang_moonbit`, `rulesets`, `moonbitlang/x` | Path sandbox, gitignore walker, atomic FS, `TxStore`, `moon check` oracle |
| `modules/cli` | `zhanshishan/liwensg_cli` | all of the above | `liwensg` CLI: `rewrite`, `rollback`, `scan`, `test`, `dump` |
| `modules/mcp` | `zhanshishan/liwensg_mcp` | all of the above | 5 transactional MCP tools over JSON-RPC 2.0 stdio |
| `modules/wasm_bridge` | `zhanshishan/liwensg_wasm` | `core`, `rule_yaml`, `lang_moonbit`, `lang_treesitter`, `rulesets` | flat JSON ABI for the static browser Playground |

The kernel is deliberately dependency-free: `modules/core/moon.pkg` imports only
`moonbitlang/core`, so it runs unchanged on `native`, `wasm`, `wasm-gc` and `js`.

## Requirements

- **MoonBit `>= 1.0.0-rc1`**, tested with `moon 0.1.20261126 (ccd306a 2026-11-26)`
- `PATH="$HOME/.moon/bin:$PATH"` (the standard installer location)
- Python 3 only for `scripts/vendor_grammars.py`
- Node.js only for the optional ESM Playground smoke check

## Installation

### Library modules from mooncakes.io

```bash
moon add zhanshishan/liwensg_core
moon add zhanshishan/liwensg_moonbit
moon add zhanshishan/liwensg_treesitter
moon add zhanshishan/liwensg_yaml
moon add zhanshishan/liwensg_rulesets
```

### CLI and MCP server

Install the published executables:

```bash
moon install zhanshishan/liwensg_cli/cmd/liwensg
moon install zhanshishan/liwensg_mcp/cmd/liwensg-mcp
```

Or build from source:

```bash
git clone https://github.com/wenhuang2333/LIWENSG.git
cd LIWENSG/code
export PATH="$HOME/.moon/bin:$PATH"
moon -C modules/cli build --target native --release
moon -C modules/mcp build --target native --release
```

The binaries are written under
`_build/native/release/build/zhanshishan/liwensg_cli/cmd/liwensg/liwensg.exe`
and `.../liwensg_mcp/cmd/liwensg-mcp/liwensg-mcp.exe`.

## Usage

### Quickest runnable example

```bash
export PATH="$HOME/.moon/bin:$PATH"
moon -C examples/quickstart run .
moon -C examples/quickstart test --target native
```

Current `moon` releases require an explicit package argument for `run`, hence
the trailing `.`.

`examples/quickstart/main.mbt` demonstrates (1) a one-round nested rewrite with
a Patience unified diff, (2) Tier 1 bisection keeping 4 valid migrations while
rejecting the syntax-breaking one, and (3) the `builtin:moonbit-1.0` rule pack
with a `PatchCertificate` whose `ReverseByteHunk` rollback is verified
bit-for-bit.

### 15-line MoonBit library snippet

This is the same logic compiled and executed by the doctest in
[`modules/lang_moonbit/README.mbt.md`](modules/lang_moonbit/README.mbt.md):

```mbt check
let engine = @engine.Engine::new()
engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
let rule = engine.compile_pattern(
  lang=@cst.LangId::MoonBit,
  pattern="$A + $B",
  rewrite="add($A, $B)",
) catch {
  _ => abort("compile failed")
}
let outcome = engine.rewrite_bytes(
  lang=@cst.LangId::MoonBit,
  source=@utf8.encode("fn f(a, b, c) { a + b + c }\n"),
  rules=[rule],
) catch {
  _ => abort("rewrite failed")
}
inspect(@utf8.decode_lossy(outcome.output_bytes),
  content="fn f(a, b, c) { add(add(a, b), c) }\n")
inspect(outcome.iterations, content="1")
```

### 5-command CLI

```bash
# 1) scan: SARIF 2.1.0 report, no writes
liwensg scan -l typescript -p 'console.log($$$A)' --format sarif -o report.sarif src/

# 2) rewrite with the Tier 2 compiler oracle, committing through the transaction layer
liwensg rewrite --rules builtin:moonbit-1.0 --type-guard --fix --cert .liwensg/tx.json src/

# 3) roll the transaction back bit-for-bit
liwensg rollback .liwensg/tx.json

# 4) run the embedded self-tests of a ruleset
liwensg test --rules builtin:moonbit-1.0

# 5) dump a CST as an S-expression
liwensg dump -l moonbit 'Array::new()'
```

`rewrite` is a dry run unless `--fix` is passed. Exit codes: `0` success,
`1` findings / `--check` changes, `2` usage or I/O error, `3` conservation
guard refusal (cycle, growth, rejected edits, stale hash, rollback mismatch).

### MCP server

```json
{
  "mcpServers": {
    "liwensg": {
      "command": "liwensg-mcp",
      "args": ["--workspace", "."]
    }
  }
}
```

Five transactional tools, in the intended order:

`sg_dump_cst` → `sg_search` → `sg_tx_preview` (`type_guard: true`) →
`sg_tx_commit` (`expected_hashes` optimistic lock) → `sg_tx_rollback`.

Tier 1 syntax guarding cannot be disabled from MCP; a commit with rejected
edits requires `allow_partial_on_reject: true`.

### Static HTML Playground

The Playground is 100 % static (no npm, no bundler, no network calls) and ships
six one-click presets, including the Tier 1 bisection view and the
`PatchCertificate` inspector.

- **Live:** <https://wenhuang2333.github.io/LIWENSG/>
- **Local:**

```bash
./scripts/build_web.sh
python3 -m http.server 8080 --directory web
# open http://localhost:8080/
```

## Reproducible benchmarks & coverage

Every figure below is **measured**, not modelled, by
`moon bench --release --target native` on an Apple M5 (24 GiB, macOS 26.5.1,
`moon 0.1.20261126`). Full raw harness output and per-suite methodology are in
[`benchmarks-report.md`](benchmarks-report.md).

| Benchmark | Measured result |
| --- | --- |
| Bench 1 — lowering throughput | 2.07 – 3.69 MB/s (full parse + CST lowering) |
| Bench 2 — indexed + Bloom + Euler pruning | **14.1×** faster than brute-force DFS |
| Bench 3 — 50-arg variadic backtrack bomb | **0.277 ms** (target < 5 ms) |
| Bench 4 — one-round interval forest | **28.4 %** faster (1.40×) than 5 reparses |
| Bench 5 — Tier 1 bisect, K = 100 | 1 / 12 / 14 parses for b = 0 / 1 / 3 |
| Bench 6 — incremental vs full fixpoint | **3.58×** faster, bit-exact output |
| Kernel third-party module dependencies | **0** (only `moonbitlang/core`) |
| Core line coverage | **74.8 %** workspace / **85.36 %** pure core (`.mbt` lines) |

Reproduce everything:

```bash
export PATH="$HOME/.moon/bin:$PATH"
moon bench --release --target native

moon -C modules/core bench --release --target native -p zhanshishan/liwensg_core/rewriter
moon -C modules/lang_moonbit bench --release --target native
moon -C modules/lang_treesitter bench --release --target native -p zhanshishan/liwensg_treesitter/tests

# coverage
rm -f _build/moonbit_coverage_*.txt
moon -C modules/core test --target native --enable-coverage
moon -C modules/core coverage report -f summary
```

## CI & verification

The GitHub Actions workflow [`ci.yml`](.github/workflows/ci.yml) runs the full
matrix on every push and pull request, and deploys the Playground on `main`:

| Phase | What runs |
| --- | --- |
| Check | `vendor_grammars.py --check`, `moon fmt --check`, multi-target `moon check --deny-warn` |
| Build | CLI + MCP native release builds, `scripts/build_web.sh`, `moon -C modules/core package` |
| Test | `core` on native/wasm-gc/js/wasm, native-capable modules on native, `lang_treesitter` + `wasm_bridge` on js, quickstart, CLI/MCP smoke tests, `.mbti` stability, coverage |

Run the same gate locally:

```bash
export PATH="$HOME/.moon/bin:$PATH"

python3 scripts/vendor_grammars.py --check
moon fmt --check

for mod in core rule_yaml lang_moonbit rulesets; do
  moon -C "modules/$mod" check --deny-warn --target all
done
for target in native js wasm-gc; do
  moon -C modules/lang_treesitter check --deny-warn --target "$target"
done
for target in js wasm-gc; do
  moon -C modules/wasm_bridge check --deny-warn --target "$target"
done

moon test --target native --deny-warn
moon -C examples/quickstart run .
moon -C examples/quickstart test --target native --deny-warn

moon -C modules/cli build --target native --release --deny-warn
moon -C modules/mcp build --target native --release --deny-warn
bash scripts/build_web.sh
moon -C modules/core package

# optional: reproduce the benchmark numbers
moon bench --release --target native
```

`moon info && git diff --exit-code -- '*.mbti'` keeps the published interfaces
stable.

## License

Apache-2.0 — see [`LICENSE`](LICENSE). Vendored tree-sitter grammar tables
retain their upstream MIT `LICENSE` files under
[`modules/lang_treesitter/grammars`](modules/lang_treesitter/grammars).
