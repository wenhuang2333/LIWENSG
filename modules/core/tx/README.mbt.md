# `liwensg_core/tx`

Transaction primitives used by the CLI, MCP server and native runtime. The key
guarantee is **bit-exact reversibility**: byte-level reverse hunks let a
committed patch certificate restore BOMs, CRLF/LF endings and a missing final
newline without a single-byte drift.

```mbt check
///|
test "core/tx: reverse hunks restore the exact original bytes" {
  let before = @utf8.encode("\u{FEFF}let a = 1\r\nlet b = 2\n")
  let after = @utf8.encode("\u{FEFF}let a = 2\r\nlet b = 2\n")
  let hunks = @tx.build_reverse_hunks(before, after)
  let restored = @tx.apply_reverse_hunks(after, hunks) catch {
    _ => abort("rollback failed")
  }
  inspect(restored == before, content="true")
}
```

Base64 is used inside `ReverseByteHunk.original_bytes_b64`, so arbitrary byte
sequences (including malformed UTF-8) round-trip safely:

```mbt check
///|
test "core/tx: base64 round-trips arbitrary bytes" {
  let bytes = @utf8.encode("LIWENSG / 中文 / 🚀")
  let encoded = @tx.base64_encode(bytes[:])
  let decoded = @tx.base64_decode(encoded[:])
  match decoded {
    Some(value) => inspect(value == bytes, content="true")
    None => abort("base64 decode returned None")
  }
}
```
