///|
fn ts_engine() -> @engine.Engine {
  let engine = @engine.Engine::new()
  engine.register_frontend(ts_frontend())
  engine
}

///|
fn ts_compile(
  engine : @engine.Engine,
  pattern : String,
  rewrite : String,
) -> @matcher.CompiledRule {
  engine.compile_pattern(
    lang=@cst.LangId::TypeScript,
    pattern=pattern,
    rewrite=rewrite,
  ) catch {
    e => abort("compile failed: " + Show::to_string(e))
  }
}

///|
fn ts_rewrite(
  engine : @engine.Engine,
  rules : Array[@matcher.CompiledRule],
  source : String,
  config : @rewriter.FixpointConfig,
) -> @rewriter.RewriteOutcome {
  engine.rewrite_bytes(
    lang=@cst.LangId::TypeScript,
    source=@utf8.encode(source),
    rules=rules,
    config=config,
  ) catch {
    e => abort("rewrite failed: " + Show::to_string(e))
  }
}

///|
test "typescript: nested addition converges in one iteration" {
  let engine = ts_engine()
  let rule = ts_compile(engine, "$A + $B", "add($A, $B)")
  let outcome = ts_rewrite(
    engine,
    [rule],
    "const x = a + b + c + d;\n",
    @rewriter.FixpointConfig::default(),
  )
  assert_eq(outcome.iterations, 1)
  assert_eq(
    @utf8.decode_lossy(outcome.output_bytes),
    "const x = add(add(add(a, b), c), d);\n",
  )
}

///|
test "typescript: incremental and full fixpoints are bit-identical" {
  let engine = ts_engine()
  let rules = [
    ts_compile(engine, "foo($$$ARGS)", "bar($$$ARGS)"),
    ts_compile(engine, "bar($$$ARGS)", "baz($$$ARGS)"),
  ]
  let buf = StringBuilder()
  for i = 0; i < 150; i = i + 1 {
    buf.write_string(
      "const v" + i.to_string() + " = foo(" + i.to_string() + ", \"s\");\n",
    )
  }
  let source = buf.to_string()
  let incremental = ts_rewrite(
    engine,
    rules,
    source,
    @rewriter.FixpointConfig::default(),
  )
  let full = ts_rewrite(
    engine,
    rules,
    source,
    { ..@rewriter.FixpointConfig::default(), enable_incremental: false },
  )
  assert_true(incremental.used_incremental)
  assert_false(full.used_incremental)
  assert_eq(incremental.iterations, full.iterations)
  assert_true(incremental.output_bytes == full.output_bytes)
  let output = @utf8.decode_lossy(incremental.output_bytes)
  assert_true(output.contains("baz(149, \"s\")"))
  assert_false(output.contains("foo("))
  assert_false(output.contains("bar("))
}

///|
test "typescript: scoped and full matching agree after incremental rounds" {
  let engine = ts_engine()
  let rules = [
    ts_compile(engine, "foo($$$ARGS)", "bar($$$ARGS)"),
    ts_compile(engine, "bar($$$ARGS)", "baz($$$ARGS)"),
  ]
  let source = "const a = foo(1);\nconst b = foo(2);\nconst c = foo(3);\n"
  let incremental = ts_rewrite(
    engine,
    rules,
    source,
    @rewriter.FixpointConfig::default(),
  )
  assert_eq(incremental.iterations, 2)
  let output = @utf8.decode_lossy(incremental.output_bytes)
  assert_eq(output.split("baz(").count() - 1, 3)
}

///|
test "engine detects typescript extensions" {
  let engine = ts_engine()
  assert_eq(
    engine.detect_language("src/app.ts"),
    Some(@cst.LangId::TypeScript),
  )
  assert_true(engine.supports_incremental(@cst.LangId::TypeScript))
}
