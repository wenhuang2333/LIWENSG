# liwensg_mcp

Transport-decoupled LIWENSG MCP server. All tool logic lives in `tools.mbt` and
`session_cache.mbt`; `protocol.mbt` only converts newline-delimited JSON-RPC 2.0
messages into tool calls, so a future HTTP/SSE transport can reuse the same
handlers.

`colmugx/mcp@0.22.0` was evaluated first but its stdio transport requires
non-standard `_meta` protocol fields on `initialize` / `tools/list`, rejecting
standard MCP handshakes. This module therefore implements the documented
JSON-RPC methods directly.

## Tools

| Tool | Writes | Purpose |
| --- | --- | --- |
| `sg_dump_cst` | no | CST kind/field/span/named nodes for one fragment |
| `sg_search` | no | structural search by pattern or rule JSON |
| `sg_tx_preview` | no | in-memory multi-file transaction + Tier 1/2 guards |
| `sg_tx_commit` | yes | atomic write after multi-file optimistic hash lock |
| `sg_tx_rollback` | yes | bit-for-bit restore from the PatchCertificate |

Guardrails: `--workspace <ROOT>` sandbox (default cwd), `realpath` jail,
`.git`/binary rejection, 2 000 files, 2 MiB per file, 256 KB diff cap, 16
drafts for 15 minutes. Tier 1 syntax guarding cannot be disabled from MCP.
Commit requires `allow_partial_on_reject: true` when the preview reported
rejections.

## Run

```bash
liwensg-mcp --workspace /path/to/repo
```

One JSON object per line on stdin/stdout. Stable tool error codes:
`CONFLICT_STALE_FILE`, `TX_NOT_FOUND_OR_EXPIRED`, `UNACKNOWLEDGED_REJECTIONS`,
`SANDBOX_VIOLATION`.
