///|
fn sample_certificate() -> @tx.PatchCertificate {
  let rejected : Array[@tx.RejectedEditInfo] = [
    {
      rule_id: "mbt.sub-to-exact-view",
      tier: @tx.RejectTier::Tier2Type,
      span: @cst.ByteSpan::new(12, 20),
      start_line: 2,
      end_line: 2,
      original_snippet: "a - b",
      attempted_snippet: "a.sub(b)",
      reason: "[E0004] no method sub on Int",
    },
  ]
  let hunks = @tx.build_reverse_hunks(b"a - b\n", b"a.sub(b)\n")
  let entries : Array[@tx.FileTxEntry] = [
    {
      path: "src/main.mbt",
      lang: @cst.LangId::MoonBit,
      before_hash: "0123456789abcdef",
      after_hash: "fedcba9876543210",
      baseline_syntax_errors: 0,
      final_syntax_errors: 0,
      iterations: 2,
      used_incremental: true,
      applied_count: 3,
      rejected_edits: rejected,
      unified_diff: "--- a/src/main.mbt\n+++ b/src/main.mbt\n",
      reverse_hunks: hunks,
    },
  ]
  {
    schema_version: @tx.CERT_SCHEMA_VERSION,
    tx_id: "tx-test-0001",
    created_at_unix: 1700000000L,
    engine_version: @tx.ENGINE_VERSION,
    workspace_root: "/tmp/ws",
    rule_ids: ["mbt.sub-to-exact-view", "mbt.add-fold"],
    tier1_syntax_guard: true,
    tier2_type_oracle: Some("moon-check"),
    tier2_verified: true,
    tier2_checks_used: 3,
    entries,
  }
}

///|
test "certificate JSON roundtrip preserves every field" {
  let cert = sample_certificate()
  let text = @tx.PatchCertificate::to_json_string(cert)
  let parsed = @tx.parse_certificate_json(text) catch {
    _ => abort("certificate parse failed")
  }
  assert_eq(parsed.schema_version, "liwensg.cert/v1")
  assert_eq(parsed.tx_id, "tx-test-0001")
  assert_eq(parsed.created_at_unix, 1700000000L)
  assert_eq(parsed.engine_version, "0.1.0")
  assert_eq(parsed.workspace_root, "/tmp/ws")
  assert_eq(parsed.rule_ids, ["mbt.sub-to-exact-view", "mbt.add-fold"])
  assert_true(parsed.tier1_syntax_guard)
  assert_eq(parsed.tier2_type_oracle, Some("moon-check"))
  assert_true(parsed.tier2_verified)
  assert_eq(parsed.tier2_checks_used, 3)
  assert_eq(parsed.entries.length(), 1)
  let entry = parsed.entries[0]
  assert_eq(entry.path, "src/main.mbt")
  assert_eq(entry.lang, @cst.LangId::MoonBit)
  assert_eq(entry.before_hash, "0123456789abcdef")
  assert_eq(entry.after_hash, "fedcba9876543210")
  assert_eq(entry.baseline_syntax_errors, 0)
  assert_eq(entry.final_syntax_errors, 0)
  assert_eq(entry.iterations, 2)
  assert_true(entry.used_incremental)
  assert_eq(entry.applied_count, 3)
  assert_eq(entry.rejected_edits.length(), 1)
  assert_eq(entry.rejected_edits[0].tier, @tx.RejectTier::Tier2Type)
  assert_eq(entry.rejected_edits[0].span.start, 12)
  assert_eq(entry.rejected_edits[0].span.end, 20)
  assert_eq(entry.rejected_edits[0].reason, "[E0004] no method sub on Int")
  assert_eq(entry.reverse_hunks.length(), cert.entries[0].reverse_hunks.length())
  assert_eq(entry.unified_diff, "--- a/src/main.mbt\n+++ b/src/main.mbt\n")
}

///|
test "certificate JSON exposes required schema keys" {
  let text = @tx.PatchCertificate::to_json_string(sample_certificate())
  for key in [
    "\"schema_version\"",
    "\"tx_id\"",
    "\"created_at_unix\"",
    "\"engine_version\"",
    "\"workspace_root\"",
    "\"rule_ids\"",
    "\"tier1_syntax_guard\"",
    "\"tier2_type_oracle\"",
    "\"tier2_verified\"",
    "\"tier2_checks_used\"",
    "\"entries\"",
    "\"before_hash\"",
    "\"after_hash\"",
    "\"reverse_hunks\"",
    "\"unified_diff\"",
  ] {
    assert_true(text.contains(key))
  }
}

///|
test "certificate rejects unknown schema version" {
  let bad = "{\"schema_version\":\"other/v9\"}"
  let rejected = try {
    let _ = @tx.parse_certificate_json(bad)
    false
  } catch {
    @tx.TxError::InvalidCertificate(_) => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "prepared tx exposes staged bytes and expected hashes" {
  let cert = sample_certificate()
  let staged : Map[String, Bytes] = Map([])
  staged.set("src/main.mbt", @utf8.encode("a.sub(b)\n"))
  let prepared = @tx.PreparedTx::new(cert, staged)
  assert_eq(prepared.staged_bytes().length(), 1)
  let expected = prepared.expected_hashes()
  assert_eq(expected.get("src/main.mbt"), Some("0123456789abcdef"))
}

///|
test "reject tier names roundtrip" {
  for tier in [
    @tx.RejectTier::Tier1Syntax,
    @tx.RejectTier::Tier2Type,
    @tx.RejectTier::BudgetExceeded,
  ] {
    assert_eq(@tx.RejectTier::from_name(tier.name()), tier)
  }
}
