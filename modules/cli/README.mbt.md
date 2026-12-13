# liwensg_cli

Native `liwensg` command line interface for the LIWENSG structural codemod
engine. Pure `modules/core` logic is wrapped by a thin
`cmd/liwensg/main.mbt`; every subcommand is directly callable from tests via
`run_cli(argv, cwd)`.

## Commands

```bash
liwensg rewrite --rules builtin:moonbit-1.0 --dry-run .
liwensg rewrite -l moonbit -p 'Array::new($$$A)' -r 'Array($$$A)' --fix .
liwensg rollback <tx_id_or_cert_path> [--force] [--workspace DIR]
liwensg scan --rules builtin:moonbit-1.0 --format sarif .
liwensg test --rules builtin:moonbit-1.0
liwensg dump -l moonbit 'fn main { let x = 1 }'
```

Formats: `pretty`, `diff`, `json`, `sarif` (OASIS SARIF 2.1.0 with
`byteOffset`/`byteLength`/`snippet`/`fixes`/`toolExecutionNotifications`) and
`github`.

Exit codes: `0` success, `1` findings / `--check` changes, `2` usage or I/O
error, `3` conservation guard refusal (cycle, growth, rejected edits, stale
hash, rollback mismatch).

`--fix` previews through `Engine::preview_transaction`, optionally with the real
`moon check` Tier 2 oracle (`--type-guard`), and only then calls
`TxStore::commit` with the prepared certificate.
