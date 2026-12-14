///|
/// Semantic node-for-node equality: kind/field *names*, spans, flags, Euler
/// links, named-child bookkeeping and source coverage. Numeric kind/field ids
/// are factory-local (a builder seeded from an older tree may intern a
/// brand-new kind at a different numeric id than a fresh full build), so they
/// are compared only by [`assert_incremental_identical`].
fn assert_incremental_equivalent(
  src1 : Bytes,
  src2 : Bytes,
  edits : Array[@cst.EditDelta],
) -> @cst.CstTree raise {
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
  let session = open_session(fe, src1)
  let result = @cst.IncrementalSession::apply_edits_and_reparse(
    session,
    edits[:],
    src2,
  ) catch {
    err => abort("reparse failed: " + Show::to_string(err))
  }
  @cst.validate_cst_invariants(result.tree()) catch {
    err => abort("invariant failed: " + @debug.to_string(err))
  }
  let full = parse_validated(fe, src2)
  assert_eq(result.tree().node_count(), full.node_count())
  assert_eq(result.tree().source(), full.source())
  for i = 0; i < full.node_count(); i = i + 1 {
    let a = result.tree().node(i)
    let b = full.node(i)
    assert_eq(result.tree().kind_name(i), full.kind_name(i))
    assert_eq(result.tree().field_name(i), full.field_name(i))
    assert_eq(a.start(), b.start())
    assert_eq(a.end(), b.end())
    assert_eq(a.flags(), b.flags())
    assert_eq(a.parent_id(), b.parent_id())
    assert_eq(a.first_child_id(), b.first_child_id())
    assert_eq(a.next_sibling_id(), b.next_sibling_id())
    assert_eq(a.prev_sibling_id(), b.prev_sibling_id())
    assert_eq(a.subtree_end(), b.subtree_end())
    assert_eq(a.named_index(), b.named_index())
    assert_eq(a.named_sibling_count(), b.named_sibling_count())
  }
  result.tree()
}

///|
/// Full numeric equality, valid when no brand-new kind shifts the intern
/// order: every id, Bloom mask and Merkle hash must match the fresh build.
fn assert_incremental_identical(
  src1 : Bytes,
  src2 : Bytes,
  edits : Array[@cst.EditDelta],
) -> Unit raise {
  let inc = assert_incremental_equivalent(src1, src2, edits)
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("TypeScriptFrontend::new")
  }
  let full = parse_validated(fe, src2)
  for i = 0; i < full.node_count(); i = i + 1 {
    let a = inc.node(i)
    let b = full.node(i)
    assert_eq(a.kind_id(), b.kind_id())
    assert_eq(a.field_id(), b.field_id())
    assert_eq(a.subtree_mask(), b.subtree_mask())
    assert_eq(a.structural_hash(), b.structural_hash())
  }
}

///|
test "incremental lowering is hash-exact after a start-of-file insertion" {
  let src1 = b"const a = 1;\nconst b = 2;\n"
  let src2 = b"\nconst a = 1;\nconst b = 2;\n"
  let edits : Array[@cst.EditDelta] = [@cst.EditDelta::new(0, 0, 1, b"\n"[:])]
  assert_incremental_identical(src1, src2, edits)
}

///|
test "incremental lowering is node-exact after multi-byte deletions" {
  let src1 = b"const abc = 123;\nconst d = 4;\n"
  let src2 = b"const a = 1;\nconst d = 4;\n"
  let edits : Array[@cst.EditDelta] = [
    @cst.EditDelta::new(7, 9, 7, b""[:]),
    @cst.EditDelta::new(13, 15, 13, b""[:]),
  ]
  assert_incremental_identical(src1, src2, edits)
}

///|
test "incremental lowering is node-exact with edits in first and last functions" {
  let src1 = b"function f1() { return 1; }\nfunction f2() { return 2; }\nfunction f3() { return 3; }\nfunction f4() { return 4; }\n"
  let src2 = b"function f1() { return 100; }\nfunction f2() { return 2; }\nfunction f3() { return 3; }\nfunction f4x() { return 400; }\n"
  // `1` -> `100` inside f1, `f4` -> `f4x`, and `4` -> `400` inside the last
  // function. The middle two functions are untouched and are copied wholesale.
  let edits : Array[@cst.EditDelta] = [
    @cst.EditDelta::new(23, 24, 26, b"100"[:]),
    @cst.EditDelta::new(93, 95, 96, b"f4x"[:]),
    @cst.EditDelta::new(107, 108, 110, b"400"[:]),
  ]
  assert_incremental_identical(src1, src2, edits)
}

///|
test "incremental lowering is node-exact with adjacent unequal edits" {
  let src1 = b"const x = 1;\nconst y = x;\n"
  let src2 = b"const xyz = 100;\nconst y = x;\n"
  let edits : Array[@cst.EditDelta] = [
    @cst.EditDelta::new(6, 7, 9, b"xyz"[:]),
    @cst.EditDelta::new(10, 11, 13, b"100"[:]),
  ]
  assert_incremental_identical(src1, src2, edits)
}

///|
test "incremental lowering is semantically exact when a new kind is introduced" {
  // The leading comment kind does not occur in `src1`, so the incremental
  // builder appends it to the seeded intern table while a fresh build assigns
  // it early. Numeric ids differ, but every name/span/link must be identical.
  let src1 = b"const a = 1;\nconst b = 2;\n"
  let src2 = b"// header\nconst a = 1;\nconst b = 2;\n"
  let edits : Array[@cst.EditDelta] = [
    @cst.EditDelta::new(0, 0, 10, b"// header\n"[:]),
  ]
  let inc = assert_incremental_equivalent(src1, src2, edits)
  assert_true(inc.node_count() > 0)
}
