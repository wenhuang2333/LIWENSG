// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

///|
fn store_temp_root(tag : String) -> String {
  "/tmp/liwensg_" + tag + "_" + @liwensg_native.now_nanos().to_string()
}

///|
fn hash_text(text : String) -> String {
  @hash.to_hex16(@hash.xxh64(@utf8.encode(text)[:]))
}

///|
fn store_prepared(
  tx_id : String,
  before : String,
  after : String,
  reject : Bool,
) -> @tx.PreparedTx {
  let before_bytes = @utf8.encode(before)
  let after_bytes = @utf8.encode(after)
  let rejected : Array[@tx.RejectedEditInfo] = Array()
  if reject {
    rejected.push({
      rule_id: "test-rule",
      tier: @tx.RejectTier::Tier2Type,
      span: @cst.ByteSpan::new(0, 1),
      start_line: 1,
      end_line: 1,
      original_snippet: "a",
      attempted_snippet: "b",
      reason: "synthetic rejection",
    })
  }
  let entry : @tx.FileTxEntry = {
    path: "a.mbt",
    lang: @cst.LangId::MoonBit,
    before_hash: hash_text(before),
    after_hash: hash_text(after),
    baseline_syntax_errors: 0,
    final_syntax_errors: 0,
    iterations: 1,
    used_incremental: false,
    applied_count: 1,
    rejected_edits: rejected,
    unified_diff: "",
    reverse_hunks: @tx.build_reverse_hunks(before_bytes, after_bytes),
  }
  let certificate : @tx.PatchCertificate = {
    schema_version: @tx.CERT_SCHEMA_VERSION,
    tx_id,
    created_at_unix: 0L,
    engine_version: @tx.ENGINE_VERSION,
    workspace_root: "",
    rule_ids: ["test-rule"],
    tier1_syntax_guard: true,
    tier2_type_oracle: None,
    tier2_verified: false,
    tier2_checks_used: 0,
    entries: [entry],
  }
  let staged : Map[String, Bytes] = Map([])
  staged.set("a.mbt", after_bytes)
  @tx.PreparedTx::new(certificate, staged)
}

///|
fn store_fixture(tag : String) -> String {
  let root = store_temp_root(tag)
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  @liwensg_native.atomic_write_text(
    @liwensg_native.path_join(root, "a.mbt"),
    "fn a() { Array::new() }\n",
    "fixture-" + @liwensg_native.now_nanos().to_string(),
  ) catch {
    _ => abort("write failed")
  }
  root
}

///|
test "tx store commit persists certificate and rollback restores bytes" {
  let root = store_fixture("store_commit")
  defer @liwensg_native.remove_dir_all(root)
  let before = @liwensg_native.read_text_file(
    @liwensg_native.path_join(root, "a.mbt"),
  ) catch {
    _ => abort("read failed")
  }
  let after = "fn a() { Array() }\n"
  let prepared = store_prepared("tx-unit-commit", before, after, false)
  let store = @liwensg_native.TxStore::new(root) catch {
    _ => abort("TxStore::new failed")
  }
  let commit = store.commit(prepared) catch { _ => abort("commit failed") }
  assert_eq(commit.files_written, 1)
  assert_true(@liwensg_native.file_exists(commit.certificate_path))
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(root, "a.mbt")) catch {
      _ => ""
    },
    after,
  )
  let certificates = store.list_certificates() catch {
    _ => abort("list failed")
  }
  assert_true(certificates.contains("tx-unit-commit"))
  let loaded = store.load_certificate("tx-unit-commit") catch {
    _ => abort("load failed")
  }
  assert_eq(loaded.entries[0].after_hash, hash_text(after))
  let rollback = store.rollback("tx-unit-commit") catch {
    _ => abort("rollback failed")
  }
  assert_eq(rollback.files_restored, 1)
  assert_true(rollback.verified)
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(root, "a.mbt")) catch {
      _ => ""
    },
    before,
  )
}

///|
test "tx store refuses unacknowledged rejections" {
  let root = store_fixture("store_reject")
  defer @liwensg_native.remove_dir_all(root)
  let before = @liwensg_native.read_text_file(
    @liwensg_native.path_join(root, "a.mbt"),
  ) catch {
    _ => abort("read failed")
  }
  let prepared = store_prepared(
    "tx-unit-reject",
    before,
    before + "// x\n",
    true,
  )
  let store = @liwensg_native.TxStore::new(root) catch {
    _ => abort("TxStore::new failed")
  }
  let rejected = try {
    let _ = store.commit(prepared)
    false
  } catch {
    @tx.TxError::UnacknowledgedRejections(count~) => {
      assert_eq(count, 1)
      true
    }
    _ => false
  }
  assert_true(rejected)
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(root, "a.mbt")) catch {
      _ => ""
    },
    before,
  )
  assert_true(
    !@liwensg_native.file_exists(store.certificate_path("tx-unit-reject")),
  )
  let acknowledged = store.commit(prepared, allow_partial_on_reject=true) catch {
    _ => abort("acknowledged commit failed")
  }
  assert_eq(acknowledged.files_written, 1)
}

///|
test "tx store optimistic lock detects drift before writing" {
  let root = store_fixture("store_stale")
  defer @liwensg_native.remove_dir_all(root)
  let before = @liwensg_native.read_text_file(
    @liwensg_native.path_join(root, "a.mbt"),
  ) catch {
    _ => abort("read failed")
  }
  let prepared = store_prepared("tx-unit-stale", before, "changed\n", false)
  let store = @liwensg_native.TxStore::new(root) catch {
    _ => abort("TxStore::new failed")
  }
  @liwensg_native.atomic_write_text(
    @liwensg_native.path_join(root, "a.mbt"),
    "drifted\n",
    "drift-" + @liwensg_native.now_nanos().to_string(),
  ) catch {
    _ => abort("drift write failed")
  }
  let stale = try {
    let _ = store.commit(prepared)
    false
  } catch {
    @tx.TxError::StaleFileConflict(paths~) => {
      assert_true(paths.contains("a.mbt"))
      true
    }
    _ => false
  }
  assert_true(stale)
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(root, "a.mbt")) catch {
      _ => ""
    },
    "drifted\n",
  )
  assert_true(
    !@liwensg_native.file_exists(store.certificate_path("tx-unit-stale")),
  )
}

///|
test "tx store rollback rejects a hash mismatch unless forced" {
  let root = store_fixture("store_mismatch")
  defer @liwensg_native.remove_dir_all(root)
  let before = @liwensg_native.read_text_file(
    @liwensg_native.path_join(root, "a.mbt"),
  ) catch {
    _ => abort("read failed")
  }
  let after = "fn a() { Array() }\n"
  let prepared = store_prepared("tx-unit-mismatch", before, after, false)
  let store = @liwensg_native.TxStore::new(root) catch {
    _ => abort("TxStore::new failed")
  }
  let _ = store.commit(prepared) catch { _ => abort("commit failed") }
  @liwensg_native.atomic_write_text(
    @liwensg_native.path_join(root, "a.mbt"),
    "hand edited\n",
    "edit-" + @liwensg_native.now_nanos().to_string(),
  ) catch {
    _ => abort("edit write failed")
  }
  let mismatch = try {
    let _ = store.rollback("tx-unit-mismatch")
    false
  } catch {
    @tx.TxError::HashMismatchOnRollback(path~, expected~, actual~) => {
      assert_eq(path, "a.mbt")
      let _ = expected
      let _ = actual
      true
    }
    _ => false
  }
  assert_true(mismatch)
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(root, "a.mbt")) catch {
      _ => ""
    },
    "hand edited\n",
  )
}
