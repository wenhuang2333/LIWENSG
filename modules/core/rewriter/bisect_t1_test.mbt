///|
fn pad3(n : Int) -> String {
  if n < 10 {
    "00" + n.to_string()
  } else if n < 100 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
/// `count` lines of `(a NNN)\n`, each exactly 8 bytes.
fn bisect_source(count : Int) -> (Bytes, Array[Int32]) {
  let buf = StringBuilder()
  let starts : Array[Int32] = Array()
  for i = 0; i < count; i = i + 1 {
    starts.push(buf.to_string().length())
    buf.write_string("(a " + pad3(i) + ")\n")
  }
  (@utf8.encode(buf.to_string()), starts)
}

///|
test "tier1 bisect isolates one bad patch among one hundred" {
  let (source, starts) = bisect_source(100)
  let tree = @cst.FrontendAdapter::parse(RwMock::new(), source)
  assert_eq(tree.error_count(), 0)
  let patches : Array[@rewriter.TextPatch] = Array()
  for i = 0; i < 100; i = i + 1 {
    let replacement = if i == 50 { "(!bad)" } else { "(ok)" }
    patches.push(rw_patch("p", starts[i], starts[i] + 7, replacement))
  }
  let result = @rewriter.bisect_safe_edits(
    RwMock::new(),
    source,
    tree,
    patches,
    0,
    64,
  )
  assert_eq(result.accepted.length(), 99)
  assert_eq(result.rejected.length(), 1)
  assert_eq(result.rejected[0].tier, @tx.RejectTier::Tier1Syntax)
  assert_true(result.parse_count <= 14)
  assert_eq(result.safe_tree.error_count(), 0)
}

///|
test "tier1 bisect isolates three bad patches within bound" {
  let (source, starts) = bisect_source(100)
  let tree = @cst.FrontendAdapter::parse(RwMock::new(), source)
  let bad = [33, 66, 99]
  let patches : Array[@rewriter.TextPatch] = Array()
  for i = 0; i < 100; i = i + 1 {
    let replacement = if bad.contains(i) { "(!bad)" } else { "(ok)" }
    patches.push(rw_patch("p", starts[i], starts[i] + 7, replacement))
  }
  let result = @rewriter.bisect_safe_edits(
    RwMock::new(),
    source,
    tree,
    patches,
    0,
    64,
  )
  assert_eq(result.accepted.length(), 97)
  assert_eq(result.rejected.length(), 3)
  assert_true(result.parse_count <= 26)
  for rejected in result.rejected {
    assert_eq(rejected.tier, @tx.RejectTier::Tier1Syntax)
  }
}

///|
test "tier1 bisect keeps the safe left half next to a bad right half" {
  let (source, starts) = bisect_source(2)
  let tree = @cst.FrontendAdapter::parse(RwMock::new(), source)
  let patches = [
    rw_patch("good", starts[0], starts[0] + 7, "(ok)"),
    rw_patch("bad", starts[1], starts[1] + 7, "(!bad)"),
  ]
  let result = @rewriter.bisect_safe_edits(
    RwMock::new(),
    source,
    tree,
    patches,
    0,
    8,
  )
  assert_eq(result.accepted.length(), 1)
  assert_eq(result.accepted[0].rule_id, "good")
  assert_eq(result.rejected.length(), 1)
  assert_eq(result.rejected[0].patch.rule_id, "bad")
}

///|
test "tier1 bisect reports budget exhaustion for pending patches" {
  let (source, starts) = bisect_source(4)
  let tree = @cst.FrontendAdapter::parse(RwMock::new(), source)
  let patches : Array[@rewriter.TextPatch] = Array()
  for i = 0; i < 4; i = i + 1 {
    let replacement = if i == 3 { "(!bad)" } else { "(ok)" }
    patches.push(rw_patch("p", starts[i], starts[i] + 7, replacement))
  }
  let result = @rewriter.bisect_safe_edits(
    RwMock::new(),
    source,
    tree,
    patches,
    0,
    1,
  )
  assert_eq(result.parse_count, 1)
  assert_eq(result.accepted.length(), 2)
  assert_eq(result.rejected.length(), 2)
  for rejected in result.rejected {
    assert_eq(rejected.tier, @tx.RejectTier::BudgetExceeded)
  }
}

///|
test "tier1 bisect never increases a dirty baseline error count" {
  let source = @utf8.encode("(!pre)\n(a 000)\n(a 001)\n")
  let tree = @cst.FrontendAdapter::parse(RwMock::new(), source)
  assert_eq(tree.error_count(), 1)
  let patches = [
    rw_patch("p0", 8, 15, "(ok)"),
    rw_patch("p1", 16, 23, "(ok)"),
  ]
  let result = @rewriter.bisect_safe_edits(
    RwMock::new(),
    source,
    tree,
    patches,
    1,
    16,
    assume_unsafe=false,
  )
  assert_eq(result.accepted.length(), 2)
  assert_eq(result.rejected.length(), 0)
  assert_eq(result.safe_tree.error_count(), 1)
}
