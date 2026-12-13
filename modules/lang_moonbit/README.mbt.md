# `liwensg_moonbit`

MoonBit frontend: a direct, iterative lowering from the `moonbitlang/parser`
`untyped_cst` into the shared LIWENSG CST arena, including the synthetic
`semantic_*` / `Flag_*` metadata filter required to keep span monotonicity.

## 15-line executable quickstart

The block below is compiled and executed by `moon test`.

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
  let outcome = engine.rewrite_bytes(lang=@cst.LangId::MoonBit, source~, rules=[
    rule,
  ]) catch {
    _ => abort("rewrite failed")
  }
  inspect(
    @utf8.decode_lossy(outcome.output_bytes),
    content="fn f(a, b, c) { add(add(a, b), c) }\n",
  )
  inspect(outcome.iterations, content="1")
}
```

Search uses the same compiled rule and returns structural captures:

```mbt check
///|
test "quickstart: capture method-call arguments" {
  let engine = @engine.Engine::new()
  engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="arr.sub($$$ARGS)",
  ) catch {
    _ => abort("compile failed")
  }
  let tree = engine.parse(
    lang=@cst.LangId::MoonBit,
    source=@utf8.encode("fn main { arr.sub(1, 2, 3) }\n"),
  ) catch {
    _ => abort("parse failed")
  }
  let hits = engine.search_tree(tree, [rule])
  inspect(hits.length(), content="1")
  match hits[0].captures.get("ARGS") {
    Some(capture) => inspect(capture.nodes().length(), content="3")
    None => abort("missing ARGS capture")
  }
}
```
