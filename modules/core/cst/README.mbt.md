# `liwensg_core/cst`

Flat, cache-friendly **CST IR** shared by every frontend: a single arena of
64-byte nodes with an Euler tour, monotone byte spans, sibling links, a
64-bit subtree Bloom mask and Merkle hashes.

Build a tree with `CstBuilder` and validate the five structural invariants:

```mbt check
///|
test "core/cst: build and validate a tiny tree" {
  let source = @utf8.encode("fn f() { 1 }")
  let builder = @cst.CstBuilder::new(source, @cst.LangId::MoonBit)
  builder.open_node("root", "", 0, source.length(), @cst.FLAG_NAMED)
  builder.open_node("number", "", 9, 10, @cst.FLAG_NAMED | @cst.FLAG_LEAF)
  builder.close_node()
  builder.close_node()
  let tree = builder.finish()
  @cst.validate_cst_invariants(tree) catch {
    _ => abort("CST invariants violated")
  }
  inspect(tree.node_count(), content="2")
  inspect(tree.node_text(1), content="1")
}
```

Every node stores `start`/`end` in UTF-8 byte coordinates; `LineIndex` maps a
byte offset to a 1-based line and UTF-16 column for SARIF and LSP consumers.

```mbt check
///|
test "core/cst: line index maps bytes to UTF-16 positions" {
  let index = @cst.LineIndex::from_bytes(@utf8.encode("a\n中文\n🚀x\n"))
  let (line, col) = index.byte_to_utf16_pos(2)
  inspect(line, content="2")
  inspect(col, content="1")
}
```
