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

// End-to-end white-box tests for the five `liwensg` subcommands. Every test
// drives `run_cli` exactly like `cmd/liwensg/main.mbt` does, so exit codes,
// stdout and stderr are observed through the same contract users see.

///|
fn cli_temp_root(tag : String) -> String {
  let dir = "/tmp/liwensg_cli_" +
    tag +
    "_" +
    @liwensg_native.now_nanos().to_string()
  @liwensg_native.ensure_dir(dir) catch {
    _ => abort("cannot create temp root " + dir)
  }
  dir
}

///|
fn cli_write(root : String, name : String, text : String) -> Unit {
  let path = @liwensg_native.path_join(root, name)
  let parent = @liwensg_native.path_dirname(path)
  @liwensg_native.ensure_dir(parent) catch {
    _ => abort("cannot create " + parent)
  }
  @liwensg_native.atomic_write_text(
    path,
    text,
    "cli-test-" + @liwensg_native.now_nanos().to_string(),
  ) catch {
    _ => abort("cannot write " + path)
  }
}

///|
fn cli_read(root : String, name : String) -> String {
  @liwensg_native.read_text_file(@liwensg_native.path_join(root, name)) catch {
    _ => abort("cannot read " + name)
  }
}

///|
fn cli_jget(json : @json.Json, key : String) -> @json.Json {
  match json {
    @json.Json::Object(map) =>
      match map.get(key) {
        Some(value) => value
        None => abort("missing JSON key " + key)
      }
    _ => abort("expected JSON object while reading " + key)
  }
}

///|
fn cli_jstring(json : @json.Json) -> String {
  match json {
    @json.Json::String(value) => value
    _ => abort("expected JSON string")
  }
}

///|
fn cli_jnumber(json : @json.Json) -> Double {
  match json {
    @json.Json::Number(value, ..) => value
    _ => abort("expected JSON number")
  }
}

///|
fn cli_jbool(json : @json.Json) -> Bool {
  match json {
    @json.Json::True => true
    @json.Json::False => false
    _ => abort("expected JSON boolean")
  }
}

///|
fn cli_jarray(json : @json.Json) -> Array[@json.Json] {
  match json {
    @json.Json::Array(items) => items
    _ => abort("expected JSON array")
  }
}

///|
fn cli_parse(text : String) -> @json.Json {
  @json.parse(text) catch {
    _ => abort("invalid JSON output:\n" + text)
  }
}

///|
fn cli_moonbit_repo(tag : String) -> String {
  let root = cli_temp_root(tag)
  cli_write(
    root, "moon.mod", "name = \"example/liwen-cli\"\nversion = \"0.1.0\"\n",
  )
  cli_write(root, "moon.pkg", "")
  root
}

///|
test "dump: renders kind, field, span, flags and subtree_end" {
  let cwd = cli_temp_root("dump")
  let result = run_cli(["dump", "-l", "moonbit", "fn main { let x = 1 }"], cwd)
  assert_eq(result.code, 0)
  assert_true(result.stdout.contains("source_file [0..21)"))
  assert_true(result.stdout.contains("fn_decl"))
  assert_true(result.stdout.contains("subtree_end="))
  assert_true(result.stdout.contains("flags="))
  assert_eq(result.stderr, "")
}

///|
test "dump: unknown language is a usage error (exit 2)" {
  let cwd = cli_temp_root("dump_bad")
  let result = run_cli(["dump", "-l", "cobol", "x"], cwd)
  assert_eq(result.code, 2)
  assert_true(result.stderr.contains("unknown language"))
}

///|
test "scan: pretty/json/sarif output and error-severity exit code" {
  let root = cli_temp_root("scan")
  cli_write(root, "a.mbt", "fn f() { let xs = Array::new() }\n")
  cli_write(
    root, "b.mbt", "fn g() {\n  let n = BigInt::from_hex(\"deadbeef\")\n  ignore(n)\n}\n",
  )
  let json_out = run_cli(
    ["scan", "--rules", "builtin:moonbit-1.0", "--format", "json", "."],
    root,
  )
  assert_eq(json_out.code, 1)
  let doc = cli_parse(json_out.stdout)
  let matches = cli_jarray(cli_jget(doc, "matches"))
  assert_eq(matches.length(), 2)
  assert_eq(cli_jnumber(cli_jget(doc, "files_scanned")), 2.0)
  let mut saw_array = false
  let mut saw_bigint = false
  for item in matches {
    let rule_id = cli_jstring(cli_jget(item, "rule_id"))
    if rule_id == "mbt-array-new-to-ctor" {
      saw_array = true
      assert_eq(cli_jnumber(cli_jget(item, "start_line")), 1.0)
      assert_eq(cli_jnumber(cli_jget(item, "byte_offset")), 18.0)
      assert_eq(cli_jnumber(cli_jget(item, "byte_length")), 12.0)
    } else if rule_id == "mbt-bigint-from-hex" {
      saw_bigint = true
      assert_eq(cli_jstring(cli_jget(item, "severity")), "error")
    }
  }
  assert_true(saw_array)
  assert_true(saw_bigint)
  let pretty = run_cli(["scan", "--rules", "builtin:moonbit-1.0", "."], root)
  assert_eq(pretty.code, 1)
  assert_true(pretty.stdout.contains("mbt-array-new-to-ctor"))
  assert_true(pretty.stdout.contains("scanned 2 file(s)"))
}

///|
test "scan: SARIF 2.1.0 document structure, regions and fixes" {
  let root = cli_temp_root("sarif")
  cli_write(root, "a.mbt", "fn f() { let xs = Array::new() }\n")
  let result = run_cli(
    ["scan", "--rules", "builtin:moonbit-1.0", "--format", "sarif", "."],
    root,
  )
  assert_eq(result.code, 0)
  let doc = cli_parse(result.stdout)
  assert_eq(cli_jstring(cli_jget(doc, "version")), "2.1.0")
  assert_eq(
    cli_jstring(cli_jget(doc, "$schema")),
    "https://json.schemastore.org/sarif-2.1.0.json",
  )
  let runs = cli_jarray(cli_jget(doc, "runs"))
  assert_eq(runs.length(), 1)
  let run = runs[0]
  let driver = cli_jget(cli_jget(run, "tool"), "driver")
  assert_eq(cli_jstring(cli_jget(driver, "name")), "liwensg")
  assert_true(cli_jstring(cli_jget(driver, "version")) != "")
  assert_true(cli_jget(driver, "rules") is @json.Json::Array(_))
  let results = cli_jarray(cli_jget(run, "results"))
  assert_eq(results.length(), 1)
  let hit = results[0]
  assert_eq(cli_jstring(cli_jget(hit, "ruleId")), "mbt-array-new-to-ctor")
  let physical = cli_jget(
    cli_jarray(cli_jget(hit, "locations"))[0],
    "physicalLocation",
  )
  let region = cli_jget(physical, "region")
  assert_eq(cli_jnumber(cli_jget(region, "startLine")), 1.0)
  assert_eq(cli_jnumber(cli_jget(region, "startColumn")), 19.0)
  assert_eq(cli_jnumber(cli_jget(region, "endLine")), 1.0)
  assert_eq(cli_jnumber(cli_jget(region, "endColumn")), 31.0)
  assert_eq(cli_jnumber(cli_jget(region, "byteOffset")), 18.0)
  assert_eq(cli_jnumber(cli_jget(region, "byteLength")), 12.0)
  assert_eq(
    cli_jstring(cli_jget(cli_jget(region, "snippet"), "text")),
    "Array::new()",
  )
  let fixes = cli_jarray(cli_jget(hit, "fixes"))
  assert_eq(fixes.length(), 1)
  let changes = cli_jarray(cli_jget(fixes[0], "artifactChanges"))
  let replacements = cli_jarray(cli_jget(changes[0], "replacements"))
  assert_eq(
    cli_jstring(cli_jget(cli_jget(replacements[0], "insertedContent"), "text")),
    "Array()",
  )
  let invocations = cli_jarray(cli_jget(run, "invocations"))
  assert_true(cli_jbool(cli_jget(invocations[0], "executionSuccessful")))
  assert_true(
    cli_jget(invocations[0], "toolExecutionNotifications")
    is @json.Json::Array(_),
  )
}

///|
test "rewrite: dry run exits 0, --check exits 1 and leaves the file untouched" {
  let root = cli_moonbit_repo("rewrite_dry")
  cli_write(
    root, "main.mbt", "fn main {\n  let xs = Array::new()\n  ignore(xs)\n}\n",
  )
  let preview = run_cli(
    ["rewrite", "--rules", "builtin:moonbit-1.0", "--format", "diff", "."],
    root,
  )
  assert_eq(preview.code, 0)
  assert_true(preview.stdout.contains("-  let xs = Array::new()"))
  assert_true(preview.stdout.contains("+  let xs = Array()"))
  assert_eq(
    cli_read(root, "main.mbt"),
    "fn main {\n  let xs = Array::new()\n  ignore(xs)\n}\n",
  )
  let check = run_cli(
    ["rewrite", "--rules", "builtin:moonbit-1.0", "--check", "."],
    root,
  )
  assert_eq(check.code, 1)
  assert_true(
    check.stdout.contains("mbt-array-new-to-ctor") ||
    check.stdout.contains("tx "),
  )
}

///|
test "rewrite: syntax-guard rejection exits 3 and keeps the file" {
  let root = cli_temp_root("rewrite_reject")
  cli_write(root, "a.mbt", "fn f(xs) { let b = xs.length() == 0 }\n")
  let result = run_cli(
    [
      "rewrite", "-l", "moonbit", "-p", "$XS.length() == 0", "-r", "BROKEN((", "--dry-run",
      ".",
    ],
    root,
  )
  assert_eq(result.code, 3)
  assert_true(result.stderr.contains("rejected"))
  assert_eq(cli_read(root, "a.mbt"), "fn f(xs) { let b = xs.length() == 0 }\n")
}

///|
test "rewrite: type-guard + fix commits, then rollback restores and verifies" {
  let root = cli_moonbit_repo("e2e")
  let original = "fn main {\n  let xs = Array::new()\n  ignore(xs)\n}\n"
  cli_write(root, "main.mbt", original)
  let fixed = run_cli(
    [
      "rewrite", "--rules", "builtin:moonbit-1.0", "--type-guard", "--fix", "--format",
      "json", ".",
    ],
    root,
  )
  assert_eq(fixed.code, 0)
  assert_eq(
    cli_read(root, "main.mbt"),
    "fn main {\n  let xs = Array()\n  ignore(xs)\n}\n",
  )
  let doc = cli_parse(fixed.stdout)
  assert_true(cli_jbool(cli_jget(doc, "committed")))
  let cert_path = cli_jstring(cli_jget(doc, "cert_path"))
  assert_true(cert_path.contains("/.liwensg/certs/"))
  let certificate = cli_jget(doc, "certificate")
  assert_true(cli_jbool(cli_jget(certificate, "tier2_verified")))
  assert_true(cli_jnumber(cli_jget(certificate, "tier2_checks_used")) >= 1.0)
  let rollback = run_cli(["rollback", cert_path], root)
  assert_eq(rollback.code, 0)
  assert_true(rollback.stdout.contains("rolled back"))
  assert_eq(cli_read(root, "main.mbt"), original)
}

///|
test "rollback: stale hash exits 3 and missing transaction exits 2" {
  let root = cli_moonbit_repo("rollback")
  cli_write(
    root, "main.mbt", "fn main {\n  let xs = Array::new()\n  ignore(xs)\n}\n",
  )
  let fixed = run_cli(
    [
      "rewrite", "--rules", "builtin:moonbit-1.0", "--fix", "--format", "json", ".",
    ],
    root,
  )
  assert_eq(fixed.code, 0)
  let cert_path = cli_jstring(cli_jget(cli_parse(fixed.stdout), "cert_path"))
  cli_write(
    root, "main.mbt", "fn main {\n  let xs = Array()\n  ignore(xs)\n}\n// drift\n",
  )
  let stale = run_cli(["rollback", cert_path], root)
  assert_eq(stale.code, 3)
  assert_true(stale.stderr.contains("hash mismatch"))
  let missing = run_cli(["rollback", "tx-does-not-exist"], root)
  assert_eq(missing.code, 2)
}

///|
test "test: builtin ruleset passes, unknown spec exits 2" {
  let root = cli_temp_root("testcmd")
  let pass = run_cli(["test", "--rules", "builtin:moonbit-1.0"], root)
  assert_eq(pass.code, 0)
  assert_true(pass.stdout.contains("summary: 17 passed, 0 failed"))
  let missing = run_cli(["test", "--rules", "builtin:no-such-set"], root)
  assert_eq(missing.code, 2)
  let bad_json = cli_temp_root("testcmd_bad")
  cli_write(bad_json, "broken.json", "{not json")
  let invalid = run_cli(["test", "--rules", "broken.json"], bad_json)
  assert_eq(invalid.code, 2)
}

///|
test "usage errors: missing or unknown subcommand exits 2" {
  let cwd = cli_temp_root("usage")
  let empty = run_cli([], cwd)
  assert_eq(empty.code, 2)
  assert_true(empty.stderr.contains("missing subcommand"))
  let unknown = run_cli(["frobnicate"], cwd)
  assert_eq(unknown.code, 2)
  assert_true(unknown.stderr.contains("unknown subcommand"))
  let help = run_cli(["--help"], cwd)
  assert_eq(help.code, 0)
  assert_true(help.stdout.contains("rewrite|rollback|scan|test|dump"))
}
