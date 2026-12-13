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
#borrow(from, to)
extern "C" fn native_rename(from : Bytes, to : Bytes) -> Int32 = "liwensg_fs_rename"

///|
#borrow(path)
extern "C" fn native_unlink(path : Bytes) -> Int32 = "liwensg_fs_unlink"

///|
#borrow(path)
extern "C" fn native_mkdir_p(path : Bytes) -> Int32 = "liwensg_fs_mkdir_p"

///|
#borrow(path)
extern "C" fn native_realpath(path : Bytes) -> Bytes = "liwensg_fs_realpath"

///|
extern "C" fn native_now_nanos() -> Int64 = "liwensg_now_nanos"

///|
/// Current wall-clock time in nanoseconds, used to build unique temp names.
pub fn now_nanos() -> Int64 {
  native_now_nanos()
}

///|
fn io_fail(path : String, detail : String) -> @tx.TxError {
  @tx.TxError::IoFailed(path~, detail~)
}

///|
fn fs_error_message(err : @fs.IOError) -> String {
  match err {
    @fs.IOError(message) => message
  }
}

///|
pub fn file_exists(path : String) -> Bool {
  @fs.path_exists(path)
}

///|
pub fn is_directory(path : String) -> Bool {
  @fs.is_dir(path) catch {
    _ => false
  }
}

///|
pub fn is_symlink(path : String) -> Bool {
  let kind = @fs.kind(path, follow_symlink=false) catch {
    _ => return false
  }
  kind is @fs.FileKind::SymLink
}

///|
pub fn read_file_bytes(path : String) -> Bytes raise @tx.TxError {
  @fs.read_file_to_bytes(path) catch {
    err => raise io_fail(path, fs_error_message(err))
  }
}

///|
pub fn read_text_file(path : String) -> String raise @tx.TxError {
  @utf8.decode_lossy(read_file_bytes(path)[:])
}

///|
pub fn file_size_bytes(path : String) -> Int64 raise @tx.TxError {
  @fs.file_size(path) catch {
    err => raise io_fail(path, fs_error_message(err))
  }
}

///|
pub fn list_dir(path : String) -> Array[String] raise @tx.TxError {
  let view = @fs.read_dir(path) catch {
    err => raise io_fail(path, fs_error_message(err))
  }
  view.to_owned()
}

///|
/// Recursive `mkdir -p`.
pub fn ensure_dir(path : String) -> Unit raise @tx.TxError {
  if path == "" || path == "." {
    return
  }
  if file_exists(path) {
    if is_directory(path) {
      return
    }
    raise io_fail(path, "path exists but is not a directory")
  }
  if native_mkdir_p(@utf8.encode(path)) != 0 {
    raise io_fail(path, "mkdir -p failed")
  }
}

///|
pub fn remove_file(path : String) -> Unit raise @tx.TxError {
  if native_unlink(@utf8.encode(path)) != 0 && file_exists(path) {
    raise io_fail(path, "unlink failed")
  }
}

///|
/// Best-effort unlink used during rollback / cleanup paths.
pub fn remove_file_quiet(path : String) -> Unit {
  let _ = native_unlink(@utf8.encode(path))
}

///|
/// Atomically replace `path` with `bytes`.
///
/// The full payload is written to `<dir>/.<name>.liwensg.tmp.<nonce>`,
/// its byte length is verified, and only then is it renamed over the target.
/// Any failure removes the temporary file.
pub fn atomic_write_file(
  path : String,
  bytes : Bytes,
  nonce : String,
) -> Unit raise @tx.TxError {
  let dir = path_dirname(path)
  ensure_dir(dir)
  let base = path_basename(path)
  let tmp = path_join(dir, "." + base + ".liwensg.tmp." + nonce)
  let mut renamed = false
  defer {
    if !renamed {
      remove_file_quiet(tmp)
    }
  }
  @fs.write_bytes_to_file(tmp, bytes) catch {
    err => raise io_fail(path, "write temp failed: " + fs_error_message(err))
  }
  let written = @fs.file_size(tmp) catch {
    err => raise io_fail(path, "stat temp failed: " + fs_error_message(err))
  }
  if written != bytes.length().to_int64() {
    raise io_fail(
      path,
      "short write: expected " +
      bytes.length().to_string() +
      " bytes, got " +
      written.to_string(),
    )
  }
  if native_rename(@utf8.encode(tmp), @utf8.encode(path)) != 0 {
    raise io_fail(path, "atomic rename failed")
  }
  renamed = true
}

///|
pub fn atomic_write_text(
  path : String,
  text : String,
  nonce : String,
) -> Unit raise @tx.TxError {
  atomic_write_file(path, @utf8.encode(text), nonce)
}

///|
pub fn atomic_rename(from : String, to : String) -> Unit raise @tx.TxError {
  ensure_dir(path_dirname(to))
  if native_rename(@utf8.encode(from), @utf8.encode(to)) != 0 {
    raise io_fail(to, "rename from " + from + " failed")
  }
}

///|
/// Canonical absolute path resolved through `realpath`; returns `""` when the
/// path does not exist.
pub fn realpath_or_empty(path : String) -> String {
  let resolved = native_realpath(@utf8.encode(path))
  if resolved.length() == 0 {
    ""
  } else {
    @utf8.decode_lossy(resolved[:])
  }
}

///|
/// Recursively remove a directory tree, best effort.
pub fn remove_dir_all(path : String) -> Unit {
  if !file_exists(path) {
    return
  }
  if !is_directory(path) {
    remove_file_quiet(path)
    return
  }
  let names = @fs.read_dir(path) catch {
    _ => return
  }
  for name in names {
    remove_dir_all(path_join(path, name))
  }
  let _ = @fs.remove_dir(path) catch {
    _ => ()
  }
}
