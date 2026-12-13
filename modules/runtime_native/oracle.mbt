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

// ---------------------------------------------------------------------------
// Process stub
// ---------------------------------------------------------------------------

///|
/// Run an argv vector without a shell. The MoonBit side never builds a command
/// string: the C stub forks, `chdir`s, `execvp`s and enforces the timeout.
#borrow(spec)
extern "C" fn native_process_run(spec : Bytes) -> Bytes = "liwensg_process_run"

///|
const PROCESS_RECORD_SEP : Char = '\u{1e}'

///|
const PROCESS_UNIT_SEP : Char = '\u{1f}'

///|
const PROCESS_HEADER_BYTES : Int = 12

///|
pub struct ProcessOutput {
  exit_code : Int32
  stdout : String
  stderr : String
  timed_out : Bool
}

///|
fn read_i32_le(bytes : BytesView, offset : Int) -> Int32 {
  let b0 = bytes[offset].to_int()
  let b1 = bytes[offset + 1].to_int()
  let b2 = bytes[offset + 2].to_int()
  let b3 = bytes[offset + 3].to_int()
  b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

///|
fn build_process_spec(
  cwd : String,
  timeout_ms : Int32,
  argv : Array[String],
) -> Bytes {
  let buf = StringBuilder()
  buf.write_string(cwd)
  buf.write_char(PROCESS_RECORD_SEP)
  buf.write_string(timeout_ms.to_string())
  buf.write_char(PROCESS_RECORD_SEP)
  let mut first = true
  for arg in argv {
    if !first {
      buf.write_char(PROCESS_UNIT_SEP)
    }
    first = false
    buf.write_string(arg)
  }
  @utf8.encode(buf.to_string())
}

///|
fn decode_process_result(raw : Bytes) -> ProcessOutput {
  if raw.length() < PROCESS_HEADER_BYTES {
    return { exit_code: -1, stdout: "", stderr: "", timed_out: false }
  }
  let code = read_i32_le(raw[:], 0)
  let out_len = read_i32_le(raw[:], 4)
  let err_len = read_i32_le(raw[:], 8)
  let total = raw.length()
  let out_start = PROCESS_HEADER_BYTES
  let out_end = if out_len < 0 || out_start + out_len > total {
    total
  } else {
    out_start + out_len
  }
  let err_start = out_end
  let err_end = if err_len < 0 || err_start + err_len > total {
    total
  } else {
    err_start + err_len
  }
  let stdout = @utf8.decode_lossy(raw[out_start:out_end])
  let stderr = @utf8.decode_lossy(raw[err_start:err_end])
  { exit_code: code, stdout, stderr, timed_out: code == -2 }
}

///|
/// Execute a program with an explicit argv vector and a hard timeout.
pub fn run_process(
  cwd : String,
  argv : Array[String],
  timeout_ms : Int32,
) -> ProcessOutput {
  let spec = build_process_spec(cwd, timeout_ms, argv)
  decode_process_result(native_process_run(spec))
}

// ---------------------------------------------------------------------------
// Oracle configuration
// ---------------------------------------------------------------------------

///|
pub(all) struct OracleConfig {
  moon_program : String
  timeout_ms : Int32
  check_args : Array[String]
  clean_build_artifacts : Bool
}

///|
pub fn OracleConfig::default() -> OracleConfig {
  {
    moon_program: "moon",
    timeout_ms: 30_000,
    check_args: ["check", "--json", "--no-mbti"],
    clean_build_artifacts: true,
  }
}

///|
/// Real-compiler Tier 2 oracle backed by `moon check --json --no-mbti`.
///
/// The staged snapshot is applied over the real workspace with a guaranteed
/// backup/restore (including timeout and error paths), the compiler is run in
/// place, and diagnostics are converted back to the caller's path convention.
pub struct MoonCheckOracle {
  config : OracleConfig
  checks : Ref[Int32]
}

///|
pub fn MoonCheckOracle::new(config? : OracleConfig) -> MoonCheckOracle {
  let cfg = match config {
    Some(value) => value
    None => OracleConfig::default()
  }
  { config: cfg, checks: Ref(0) }
}

///|
pub fn MoonCheckOracle::checks_run(self : MoonCheckOracle) -> Int32 {
  self.checks.val
}

// ---------------------------------------------------------------------------
// Diagnostic parsing
// ---------------------------------------------------------------------------

///|
fn parse_uint(text : String) -> Int32 {
  let mut value : Int32 = 0
  let mut started = false
  for i = 0; i < text.length(); i = i + 1 {
    let c = text.get_char(i).unwrap()
    if c >= '0' && c <= '9' {
      value = value * 10 + (c.to_int() - '0'.to_int())
      started = true
    } else if started {
      break
    }
  }
  value
}

///|
fn parse_loc(loc : String) -> (Int32, Int32, Int32, Int32) {
  let parts = split_on_char(loc[:], ':')
  if parts.length() < 3 {
    return (1, 1, 1, 1)
  }
  let start_line = parse_uint(parts[0])
  let middle = split_on_char(parts[1][:], '-')
  let start_col = parse_uint(middle[0])
  let end_line = if middle.length() > 1 {
    parse_uint(middle[1])
  } else {
    start_line
  }
  let end_col = parse_uint(parts[2])
  (start_line, start_col, end_line, end_col)
}

///|
fn trim_ascii(text : String) -> String {
  let mut start = 0
  let mut end = text.length()
  while start < end {
    let c = text.get_char(start).unwrap()
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      start = start + 1
    } else {
      break
    }
  }
  while end > start {
    let c = text.get_char(end - 1).unwrap()
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      end = end - 1
    } else {
      break
    }
  }
  text[start:end].to_owned()
}

///|
fn join_from(parts : Array[String], start : Int, sep : String) -> String {
  let buf = StringBuilder()
  for i = start; i < parts.length(); i = i + 1 {
    if i > start {
      buf.write_string(sep)
    }
    buf.write_string(parts[i])
  }
  buf.to_string()
}

///|
fn map_diagnostic_path(
  path : String,
  root : String,
  staged_abs : Map[String, String],
) -> String {
  let canonical = match realpath_or_empty(path) {
    "" => lexical_normalize(path)
    value => value
  }
  match staged_abs.get(canonical) {
    Some(key) => key
    None => relative_posix(canonical, root)
  }
}

///|
fn parse_json_diagnostics(
  text : String,
  root : String,
  staged_abs : Map[String, String],
) -> Array[@tx.SemanticDiagnostic]? {
  let json = @json.parse(text) catch {
    _ => return None
  }
  let object = match json {
    @json.Json::Object(map) => map
    _ => return None
  }
  let values = match object.get("diagnostics") {
    Some(@json.Json::Array(items)) => items
    _ => return None
  }
  let out : Array[@tx.SemanticDiagnostic] = Array()
  for item in values {
    let fields = match item {
      @json.Json::Object(map) => map
      _ => continue
    }
    let path = match fields.get("path") {
      Some(@json.Json::String(value)) => value
      _ => ""
    }
    if path == "" {
      continue
    }
    let level = match fields.get("level") {
      Some(@json.Json::String(value)) => value
      _ => "error"
    }
    let message = match fields.get("message") {
      Some(@json.Json::String(value)) => value
      _ => ""
    }
    let loc = match fields.get("loc") {
      Some(@json.Json::String(value)) => value
      _ => ""
    }
    let (start_line, start_col, end_line, end_col) = parse_loc(loc)
    let severity = if level == "warning" {
      @tx.OracleSeverity::Warning
    } else {
      @tx.OracleSeverity::Error
    }
    let code : String? = match fields.get("error_code") {
      Some(@json.Json::Number(value, ..)) => {
        let digits = value.to_int().to_string()
        Some(
          (if severity == @tx.OracleSeverity::Warning {
            "W"
          } else {
            "E"
          }) + digits,
        )
      }
      _ => None
    }
    out.push({
      file: map_diagnostic_path(path, root, staged_abs),
      start_line,
      start_col,
      end_line,
      end_col,
      severity,
      code,
      message,
    })
  }
  Some(out)
}

///|
fn parse_text_diagnostics(
  text : String,
  root : String,
  staged_abs : Map[String, String],
) -> Array[@tx.SemanticDiagnostic] {
  let out : Array[@tx.SemanticDiagnostic] = Array()
  for raw_line in split_on_char(text[:], '\n') {
    let line = trim_ascii(raw_line)
    if line == "" {
      continue
    }
    let parts = split_on_char(line[:], ':')
    if parts.length() < 4 {
      continue
    }
    let path = trim_ascii(parts[0])
    if !(path.has_suffix(".mbt") || path.has_suffix(".mbti")) {
      continue
    }
    if parse_uint(parts[1]) == 0 {
      continue
    }
    let location = trim_ascii(parts[1]) + ":" + trim_ascii(parts[2]) + ":" + trim_ascii(parts[3])
    let (start_line, start_col, end_line, end_col) = parse_loc(location)
    let mut severity = @tx.OracleSeverity::Error
    if line.contains("Warning") || line.contains("warning") {
      severity = @tx.OracleSeverity::Warning
    }
    let message = trim_ascii(join_from(parts, 4, ":"))
    out.push({
      file: map_diagnostic_path(path, root, staged_abs),
      start_line,
      start_col,
      end_line,
      end_col,
      severity,
      code: None,
      message,
    })
  }
  out
}

// ---------------------------------------------------------------------------
// Backup-swap workspace management
// ---------------------------------------------------------------------------

///|
priv struct SwappedFile {
  abs : String
  original : Bytes?
}

///|
fn staged_absolute_path(root : String, key : String) -> String {
  if path_is_absolute(key) {
    lexical_normalize(key)
  } else {
    lexical_normalize(path_join(root, key))
  }
}

///|
/// Write a staged snapshot over the workspace, returning enough information to
/// restore every original byte stream.
fn apply_staged_snapshot(
  root : String,
  staged_files : Map[String, Bytes],
) -> Array[SwappedFile] raise @tx.OracleError {
  let backups : Array[SwappedFile] = Array()
  for key, bytes in staged_files {
    let abs = staged_absolute_path(root, key)
    let original = if file_exists(abs) {
      Some(
        read_file_bytes(abs) catch {
          err => raise @tx.OracleError::ExecutionFailed(Show::to_string(err))
        },
      )
    } else {
      None
    }
    backups.push({ abs, original })
    atomic_write_file(abs, bytes, "oracle-" + now_nanos().to_string()) catch {
      err => raise @tx.OracleError::ExecutionFailed(Show::to_string(err))
    }
  }
  backups
}

///|
/// Restore the exact pre-oracle state, including deleting files that did not
/// exist before. Best effort: a restore failure never masks a check failure.
fn restore_staged_snapshot(backups : Array[SwappedFile]) -> Unit {
  for backup in backups {
    match backup.original {
      Some(bytes) =>
        atomic_write_file(
          backup.abs,
          bytes,
          "restore-" + now_nanos().to_string(),
        ) catch {
          _ => ()
        }
      None => remove_file_quiet(backup.abs)
    }
  }
}

///|
fn build_staged_abs_map(
  root : String,
  staged_files : Map[String, Bytes],
) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  for key, _bytes in staged_files {
    let abs = staged_absolute_path(root, key)
    let canonical = match realpath_or_empty(abs) {
      "" => abs
      value => value
    }
    out.set(canonical, key)
  }
  out
}

///|
fn remove_if_created(root : String, dir : String, existed : Bool) -> Unit {
  if !existed {
    remove_dir_all(path_join(root, dir))
  }
}

// ---------------------------------------------------------------------------
// SemanticOracle implementation
// ---------------------------------------------------------------------------

///|
pub impl @tx.SemanticOracle for MoonCheckOracle with fn name(_self) {
  "moon-check"
}

///|
pub impl @tx.SemanticOracle for MoonCheckOracle with fn check(
  self,
  workspace_root,
  staged_files,
) {
  self.checks.val = self.checks.val + 1
  let root = match realpath_or_empty(workspace_root) {
    "" => lexical_normalize(workspace_root)
    value => value
  }
  let build_existed = file_exists(path_join(root, "_build"))
  let target_existed = file_exists(path_join(root, "target"))
  let mooncakes_existed = file_exists(path_join(root, ".mooncakes"))
  defer {
    if self.config.clean_build_artifacts {
      remove_if_created(root, "_build", build_existed)
      remove_if_created(root, "target", target_existed)
      remove_if_created(root, ".mooncakes", mooncakes_existed)
    }
  }
  let backups = apply_staged_snapshot(root, staged_files)
  defer {
    restore_staged_snapshot(backups)
  }
  let staged_abs = build_staged_abs_map(root, staged_files)
  let argv : Array[String] = Array()
  argv.push(self.config.moon_program)
  for arg in self.config.check_args {
    argv.push(arg)
  }
  let result = run_process(root, argv, self.config.timeout_ms)
  if result.timed_out {
    raise @tx.OracleError::Timeout(self.config.timeout_ms)
  }
  if result.exit_code == -1 || result.exit_code == -3 {
    raise @tx.OracleError::ExecutionFailed(
      "failed to execute " + self.config.moon_program + ": " + result.stderr,
    )
  }
  let combined = result.stdout + "\n" + result.stderr
  match parse_json_diagnostics(result.stdout, root, staged_abs) {
    Some(diagnostics) => diagnostics
    None => parse_text_diagnostics(combined, root, staged_abs)
  }
}
