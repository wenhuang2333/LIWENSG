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

// Flagship end-to-end test: the real `moon check` oracle drives Tier 2
// type-conservation over a freshly generated MoonBit package.

///|
fn oracle_temp_root(tag : String) -> String {
  "/tmp/liwensg_" + tag + "_" + @liwensg_native.now_nanos().to_string()
}

///|
fn oracle_write(path : String, text : String) -> Unit raise @tx.TxError {
  @liwensg_native.atomic_write_text(
    path,
    text,
    "test-" + @liwensg_native.now_nanos().to_string(),
  )
}

///|
fn oracle_make_package(dir : String, source : String) -> Unit raise @tx.TxError {
  @liwensg_native.ensure_dir(dir)
  let header =
    #|name = "example/e2e"
    #|version = "0.1.0"
    #|
  oracle_write(@liwensg_native.path_join(dir, "moon.mod"), header)
  oracle_write(@liwensg_native.path_join(dir, "moon.pkg"), "")
  oracle_write(@liwensg_native.path_join(dir, "main.mbt"), source)
}

///|
fn count_occurrences(text : String, needle : String) -> Int32 {
  if needle == "" {
    return 0
  }
  let mut count = 0
  let mut i = 0
  while i + needle.length() <= text.length() {
    if text[i:i + needle.length()] == needle[:] {
      count = count + 1
      i = i + needle.length()
    } else {
      i = i + 1
    }
  }
  count
}

///|
fn e2e_source() -> String {
  let text =
    #|priv struct Counter {
    #|  n : Int
    #|}
    #|
    #|fn Counter::sub(self : Counter, start~ : Int32 = 0, end? : Int32) -> Counter {
    #|  ignore(start)
    #|  ignore(end)
    #|  self
    #|}
    #|
    #|fn array_calls(xs : Array[Int]) -> Unit {
    #|  ignore(xs.sub(start=0, end=1))
    #|  ignore(xs.sub(start=1, end=2))
    #|  ignore(xs.sub(start=2))
    #|  ignore(xs.sub(start=0, end=xs.length()))
    #|  ignore(xs.sub(end=3))
    #|  ignore(xs.sub())
    #|}
    #|
    #|fn bytes_calls(bs : Bytes) -> Unit {
    #|  ignore(bs.sub(start=0, end=1))
    #|  ignore(bs.sub(start=1))
    #|  ignore(bs.sub(end=2))
    #|  ignore(bs.sub())
    #|}
    #|
    #|fn counter_call(c : Counter) -> Unit {
    #|  ignore(c.sub(start=0, end=1))
    #|}
    #|
  text
}

///|
fn line_shift_source() -> String {
  let text =
    #|fn preexisting() -> Int {
    #|  "not an int"
    #|}
    #|
    #|fn slice(xs : Array[Int]) -> Unit {
    #|  ignore(xs.sub(start=0, end=1))
    #|}
    #|
  text
}

///|
fn build_engine() -> @engine.Engine {
  let engine = @engine.Engine::new()
  let frontend = @liwensg_moonbit.MoonBitFrontend::new()
  engine.register_frontend(frontend)
  engine
}

///|
test "flagship: real moon check Tier 2 rejects the Counter::sub edit" {
  let dir = oracle_temp_root("oracle_e2e")
  @liwensg_native.ensure_dir(dir) catch {
    err => abort("ensure_dir failed: " + Show::to_string(err))
  }
  defer @liwensg_native.remove_dir_all(dir)
  let source = e2e_source()
  oracle_make_package(dir, source) catch {
    err => abort("package setup failed: " + Show::to_string(err))
  }
  let engine = build_engine()
  let rule = @liwensg_rulesets.rule_mbt_sub_to_exact_view()
  let compiled = engine.compile_rule(rule) catch {
    err => abort("compile_rule failed: " + Show::to_string(err))
  }
  let guard_cfg : @tx.TypeGuardConfig = {
    enabled: true,
    max_type_checks: 4,
    per_check_timeout_ms: 60_000,
    deny_new_warnings: false,
    proximity_lines: 2,
  }
  let oracle = @liwensg_native.MoonCheckOracle::new()
  let prepared = engine.preview_transaction(
    workspace_root=dir,
    files=[(@cst.LangId::MoonBit, "main.mbt", @utf8.encode(source))],
    rules=[compiled],
    oracle~,
    type_guard=guard_cfg,
  ) catch {
    err => abort("preview_transaction failed: " + Show::to_string(err))
  }
  let certificate = prepared.certificate
  let entry = certificate.entries[0]
  assert_true(certificate.tier2_verified)
  assert_true(certificate.tier2_checks_used <= 4)
  assert_eq(certificate.tier2_type_oracle, Some("moon-check"))
  assert_true(entry.applied_count >= 2)
  assert_eq(entry.rejected_edits.length(), 1)
  let rejected = entry.rejected_edits[0]
  assert_true(rejected.tier == @tx.RejectTier::Tier2Type)
  assert_true(rejected.reason.contains("exact_view"))
  // The oracle must restore the on-disk workspace after preview.
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(dir, "main.mbt")) catch {
      _ => ""
    },
    source,
  )
  // Guard: unacknowledged rejection aborts the commit with zero writes.
  let store = @liwensg_native.TxStore::new(dir) catch {
    err => abort("TxStore::new failed: " + Show::to_string(err))
  }
  let unacknowledged = try {
    let _ = store.commit(prepared)
    false
  } catch {
    @tx.TxError::UnacknowledgedRejections(count~) => {
      assert_eq(count, 1)
      true
    }
    _ => false
  }
  assert_true(unacknowledged)
  assert_true(
    !@liwensg_native.file_exists(store.certificate_path(certificate.tx_id)),
  )
  // Commit with explicit acknowledgement.
  let commit = store.commit(prepared, allow_partial_on_reject=true) catch {
    err => abort("commit failed: " + Show::to_string(err))
  }
  assert_eq(commit.files_written, 1)
  assert_true(@liwensg_native.file_exists(commit.certificate_path))
  let committed = @liwensg_native.read_text_file(
    @liwensg_native.path_join(dir, "main.mbt"),
  ) catch {
    _ => ""
  }
  assert_eq(count_occurrences(committed, ".exact_view("), 10)
  assert_eq(count_occurrences(committed, ".sub("), 1)
  // Real compiler: the committed workspace has no errors.
  let check = @liwensg_native.run_process(
    dir,
    ["moon", "check", "--json", "--no-mbti"],
    60_000,
  )
  assert_eq(check.exit_code, 0)
  assert_true(check.stdout.contains("\"status\":\"success\""))
  assert_true(!check.stdout.contains("\"level\":\"error\""))
  // Rollback restores the original bytes bit-for-bit.
  let rollback = store.rollback(certificate.tx_id) catch {
    err => abort("rollback failed: " + Show::to_string(err))
  }
  assert_eq(rollback.files_restored, 1)
  assert_true(rollback.verified)
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(dir, "main.mbt")) catch {
      _ => ""
    },
    source,
  )
}

///|
test "guard: stale file conflict writes zero files" {
  let dir = oracle_temp_root("oracle_stale")
  @liwensg_native.ensure_dir(dir) catch {
    err => abort("ensure_dir failed: " + Show::to_string(err))
  }
  defer @liwensg_native.remove_dir_all(dir)
  let source = e2e_source()
  oracle_make_package(dir, source) catch {
    err => abort("package setup failed: " + Show::to_string(err))
  }
  let engine = build_engine()
  let compiled = engine.compile_rule(
    @liwensg_rulesets.rule_mbt_sub_to_exact_view(),
  ) catch {
    err => abort("compile_rule failed: " + Show::to_string(err))
  }
  let guard_cfg : @tx.TypeGuardConfig = {
    enabled: true,
    max_type_checks: 4,
    per_check_timeout_ms: 60_000,
    deny_new_warnings: false,
    proximity_lines: 2,
  }
  let prepared = engine.preview_transaction(
    workspace_root=dir,
    files=[(@cst.LangId::MoonBit, "main.mbt", @utf8.encode(source))],
    rules=[compiled],
    oracle=@liwensg_native.MoonCheckOracle::new(),
    type_guard=guard_cfg,
  ) catch {
    err => abort("preview_transaction failed: " + Show::to_string(err))
  }
  let drifted = source + "// drifted after preview\n"
  oracle_write(@liwensg_native.path_join(dir, "main.mbt"), drifted) catch {
    err => abort("drift write failed: " + Show::to_string(err))
  }
  let store = @liwensg_native.TxStore::new(dir) catch {
    err => abort("TxStore::new failed: " + Show::to_string(err))
  }
  let stale = try {
    let _ = store.commit(prepared, allow_partial_on_reject=true)
    false
  } catch {
    @tx.TxError::StaleFileConflict(paths~) => {
      assert_true(paths.contains("main.mbt"))
      true
    }
    _ => false
  }
  assert_true(stale)
  assert_eq(
    @liwensg_native.read_text_file(@liwensg_native.path_join(dir, "main.mbt")) catch {
      _ => ""
    },
    drifted,
  )
  assert_true(
    !@liwensg_native.file_exists(
      store.certificate_path(prepared.certificate.tx_id),
    ),
  )
}

///|
test "line-shift projection ignores a pre-existing real type error" {
  let dir = oracle_temp_root("oracle_lineshift")
  @liwensg_native.ensure_dir(dir) catch {
    err => abort("ensure_dir failed: " + Show::to_string(err))
  }
  defer @liwensg_native.remove_dir_all(dir)
  let source = line_shift_source()
  oracle_make_package(dir, source) catch {
    err => abort("package setup failed: " + Show::to_string(err))
  }
  let engine = build_engine()
  let compiled = engine.compile_rule(
    @liwensg_rulesets.rule_mbt_sub_to_exact_view(),
  ) catch {
    err => abort("compile_rule failed: " + Show::to_string(err))
  }
  let guard_cfg : @tx.TypeGuardConfig = {
    enabled: true,
    max_type_checks: 4,
    per_check_timeout_ms: 60_000,
    deny_new_warnings: false,
    proximity_lines: 2,
  }
  let prepared = engine.preview_transaction(
    workspace_root=dir,
    files=[(@cst.LangId::MoonBit, "main.mbt", @utf8.encode(source))],
    rules=[compiled],
    oracle=@liwensg_native.MoonCheckOracle::new(),
    type_guard=guard_cfg,
  ) catch {
    err => abort("preview_transaction failed: " + Show::to_string(err))
  }
  let certificate = prepared.certificate
  let entry = certificate.entries[0]
  assert_true(certificate.tier2_verified)
  assert_eq(certificate.tier2_checks_used, 2)
  assert_eq(entry.applied_count, 1)
  assert_true(entry.rejected_edits.is_empty())
}

///|
test "sandbox violation rejects parent-directory escapes" {
  let root = oracle_temp_root("oracle_sandbox")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer @liwensg_native.remove_dir_all(root)
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let escaped = try {
    let _ = sandbox.resolve("../escape.mbt")
    false
  } catch {
    @tx.TxError::SandboxViolation(_) => true
    _ => false
  }
  assert_true(escaped)
  let inside = sandbox.resolve("normal.mbt") catch {
    _ => abort("resolve inside failed")
  }
  assert_true(inside.has_suffix("/normal.mbt"))
}
