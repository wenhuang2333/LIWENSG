# LIWENSG Quickstart

A single runnable program that demonstrates the three core guarantees of
LIWENSG in about one screen of output:

1. **One-round nested rewrite** — `a + b + c` becomes `add(add(a, b), c)` in a
   single fixpoint iteration, rendered as a Patience unified diff.
2. **Tier 1 syntax-conserving bisection** — five `init($X)` calls are migrated;
   the one call whose rewrite would not parse (`init(1 + 2)` →
   `let 1 + 2 = 0`) is isolated by delta-debugging and rejected, while the four
   valid calls are kept.
3. **Built-in `builtin:moonbit-1.0` rule pack** — 17 zero-collision
   configurations run through `Engine::preview_transaction`, producing a
   `PatchCertificate`; its `ReverseByteHunk`s are then applied to the staged
   bytes and verified to restore the input **bit-for-bit**.

## Run

From the repository root:

```bash
export PATH="$HOME/.moon/bin:$PATH"
moon -C examples/quickstart run .
```

The example is also a regular `moon.work` member, so it builds with the rest of
the workspace. `moon -C examples/quickstart run` (without `.`) is not accepted
by current `moon` releases, which require an explicit package argument.

## Test

```bash
moon -C examples/quickstart test --target native
```

`quickstart_test.mbt` asserts every number printed by `main`: the exact
rewritten output and iteration count, the `4 applied / 1 rejected` Tier 1
result with its `Tier1Syntax` evidence, and `rollback_ok == true`.

## What to read next

- `main.mbt` — the three demos, each kept to a handful of lines.
- [`../../modules/core/README.mbt.md`](../../modules/core/README.mbt.md) — the
  zero-dependency kernel.
- [`../../README.md`](../../README.md) — full project documentation.

## License

Apache-2.0.
