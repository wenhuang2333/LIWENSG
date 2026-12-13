# liwensg_native

Shared native runtime for LIWENSG, used by both the CLI and the MCP server.

- **`PathSandbox`** — canonicalises workspace paths (`.` / `..` / symlinks),
  rejects escapes and `.git/` internals, detects binary files and enforces a
  maximum source size.
- **`WorkspaceWalker`** — deterministic recursive walk with `.gitignore`
  cascade semantics, default ignores and `--glob` include/exclude filters.
- **`atomic_fs`** — write-then-verify-then-rename atomic filesystem helpers.
- **`TxStore`** — optimistic-lock multi-file commit with a WAL-first
  `PatchCertificate`, plus bit-exact `ReverseByteHunk` rollback.
- **`MoonCheckOracle`** — runs the real `moon check --json --no-mbti` compiler
  with a backup-swap overlay that always restores the workspace bit-for-bit
  (including timeout and error paths), parses the JSON diagnostics with a
  text fallback, and maps file paths back to the caller's path convention.

Empirical note: `moon check --patch-file` in `moon 0.1.20261126` requires an
undocumented `patches` / `drops` JSON schema and does not apply unified diffs,
so the oracle uses the Plan B backup-swap strategy. `moon check` also exits 0
even when diagnostics contain errors, so the parsed `status` / diagnostics are
authoritative.

The module never shells out through a shell string: `process_stub.c` executes
an explicit argv vector with `fork` + `execvp`, captures stdout/stderr and
enforces a hard timeout.
