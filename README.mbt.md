# LIWENSG

**LIWENSG** — a pure-MoonBit **incremental fixpoint, two-tier conserved
(CST syntax × compiler types) transactional structural rewriting and codemod
infrastructure engine** for multi-language repositories and AI coding agents.

> Zero third-party dependencies in the kernel · `Tree::edit` incremental
> fixpoint · `moon check` type bisection self-healing · multi-file
> `PatchCertificate` rollback · MCP transactional editing · zero-install
> Wasm/JS browser Playground.

[▶ 10-second Playground](web/) · [📦 Zero-dependency kernel](modules/core/README.mbt.md) ·
[🛡️ Tier 2 type self-healing](#two-tier-conservation) ·
[🧭 Ecosystem map](#where-liwensg-fits)

---

## Where LIWENSG fits

```text
  moongrep / LunaShield            LIWENSG                     moongraft
  ─────────────────────           ─────────────────────       ─────────────
  discovery & read-only SAST  ──▶  safe transactional     ──▶  three-way merge
  (38k / 52k LOC, 0-byte fix)      rewrite (2-tier guard)       conflict resolution
```

`moongrep` and `LunaShield` tell you *what* to change. LIWENSG is the missing
**safe rewrite layer** that changes it without breaking syntax or types, and can
roll every byte back.

## Two-tier conservation

**Tier 1 — syntax.** Every accepted patch batch is re-parsed; if it would add a
syntax error, delta-debugging bisection keeps the maximal safe subset.

**Tier 2 — types.** With `--type-guard`, the rewritten workspace is checked by a
real compiler oracle (`MoonCheckOracle` by default, or any `SemanticOracle`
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

## Measured numbers

Real `moon bench --release --target native` results on an Apple M5
(full details and reproduction commands in
[`benchmarks-report.md`](benchmarks-report.md)):

| Metric | Measured |
| --- | --- |
| Kernel third-party module dependencies | **0** (only `moonbitlang/core`) |
| Indexed pruning vs brute-force DFS | **14.1×** faster |
| 50-arg variadic backtrack bomb | **0.277 ms** (< 5 ms target) |
| Incremental vs full fixpoint (bit-exact) | **3.58×** faster |
| Tier 1 bisect, K=100, b=3 | **14** re-parses (≤ 26) |
| Core line coverage | **76.1 %** workspace / **85.4 %** pure core |

## 15-line executable quickstart

The same block is compiled and executed by `moon test` in
[`modules/lang_moonbit/README.mbt.md`](modules/lang_moonbit/README.mbt.md).

```mbt check
///|
test "quickstart: nested add rewrite" {
  let engine = @engine.Engine::new()
  engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="$A + $B",
    rewrite="add($A, $B)",
  ) catch {
    _ => abort("compile failed")
  }
  let source = @utf8.encode("fn f(a, b, c) { a + b + c }\n")
  let outcome = engine.rewrite_bytes(
    lang=@cst.LangId::MoonBit,
    source~,
    rules=[rule],
  ) catch {
    _ => abort("rewrite failed")
  }
  inspect(
    @utf8.decode_lossy(outcome.output_bytes),
    content="fn f(a, b, c) { add(add(a, b), c) }\n",
  )
  inspect(outcome.iterations, content="1")
}
```

## 5-command CLI

```bash
# build / install the CLI
moon -C modules/cli build --release

# 1) scan (SARIF / JSON / GitHub annotations)
liwensg scan -l typescript -p 'console.log($$$A)' --format sarif -o report.sarif src/

# 2) rewrite (dry-run by default; --fix writes through the transaction layer)
liwensg rewrite -l typescript -p 'console.log($$$A)' -r 'logger.info($$$A)' --fix src/

# 3) type-guarded MoonBit migration with a patch certificate
liwensg rewrite --rules builtin:moonbit-1.0 --type-guard --fix --cert .liwensg/tx.json src/

# 4) rollback the transaction bit-for-bit
liwensg rollback .liwensg/tx.json

# 5) dump a CST
liwensg dump -l moonbit 'Array::new()'
```

## MCP server (five transactional tools)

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

Tools: `sg_dump_cst` → `sg_search` → `sg_tx_preview` (`type_guard: true`) →
`sg_tx_commit` (`expected_hashes` optimistic lock) → `sg_tx_rollback`.

## Playground

The GitHub Pages Playground is 100 % static and needs no install:

```bash
./scripts/build_web.sh
python3 -m http.server 8080 --directory web
# open http://localhost:8080/
```

It ships six one-click presets, including the Tier 1 bisection self-healing view
and the `PatchCertificate` inspector.

## Verify

```bash
export PATH="$HOME/.moon/bin:$PATH"
python3 scripts/vendor_grammars.py --check
moon fmt --check
moon check --target all
moon test --target native --deny-warn
moon bench --release --target native
```

## License

Apache-2.0. Vendored tree-sitter grammar tables retain their upstream MIT
`LICENSE`.
