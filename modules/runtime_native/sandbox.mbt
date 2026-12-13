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
/// Maximum number of bytes scanned when deciding whether a file is binary.
const BINARY_PROBE_LIMIT : Int = 8192

///|
/// Default upper bound for a single source file (2 MiB).
pub const DEFAULT_MAX_FILE_BYTES : Int64 = 2_097_152

///|
/// Path jail rooted at a canonical workspace directory.
///
/// Every path handed to the sandbox is resolved through `realpath` (so `..`
/// and symlinks cannot escape), checked to stay under the root, and rejected
/// when any path component is `.git`. Reading additionally enforces a size
/// cap and returns `None` for binary payloads.
pub struct PathSandbox {
  root : String
  max_file_bytes : Int64
  allow_git_dir : Bool
}

///|
pub fn PathSandbox::new(
  root : String,
  max_file_bytes? : Int64 = DEFAULT_MAX_FILE_BYTES,
  allow_git_dir? : Bool = false,
) -> PathSandbox raise @tx.TxError {
  let canonical = match realpath_or_empty(root) {
    "" => {
      if file_exists(root) {
        raise @tx.TxError::IoFailed(path=root, detail="realpath failed")
      }
      ensure_dir(root)
      match realpath_or_empty(root) {
        "" => raise @tx.TxError::IoFailed(path=root, detail="realpath failed")
        value => value
      }
    }
    value => value
  }
  { root: canonical, max_file_bytes, allow_git_dir }
}

///|
pub fn PathSandbox::root(self : PathSandbox) -> String {
  self.root
}

///|
pub fn PathSandbox::max_file_bytes(self : PathSandbox) -> Int64 {
  self.max_file_bytes
}

///|
fn contains_dot_git(relative : String) -> Bool {
  for part in split_on_char(relative[:], '/') {
    if part == ".git" {
      return true
    }
  }
  false
}

///|
/// Resolve `path` (absolute or relative to the sandbox root) to a canonical
/// absolute path inside the jail.
pub fn PathSandbox::resolve(
  self : PathSandbox,
  path : String,
) -> String raise @tx.TxError {
  let posix = to_posix(path)
  let joined = if path_is_absolute(posix) {
    lexical_normalize(posix)
  } else {
    lexical_normalize(path_join(self.root, posix))
  }
  let canonical = if file_exists(joined) {
    match realpath_or_empty(joined) {
      "" => joined
      value => value
    }
  } else {
    // The leaf may not exist yet (new file). Resolve its parent so that a
    // symlinked directory cannot smuggle us outside the jail.
    let parent = path_dirname(joined)
    let leaf = path_basename(joined)
    let resolved_parent = match realpath_or_empty(parent) {
      "" => parent
      value => value
    }
    lexical_normalize(path_join(resolved_parent, leaf))
  }
  if !(canonical == self.root || has_path_prefix(canonical, self.root)) {
    raise @tx.TxError::SandboxViolation(path=path)
  }
  let relative = relative_posix(canonical, self.root)
  if !self.allow_git_dir && contains_dot_git(relative) {
    raise @tx.TxError::SandboxViolation(path=path)
  }
  canonical
}

///|
/// Sandbox-relative POSIX path for an absolute path inside the jail.
pub fn PathSandbox::relative(self : PathSandbox, abs_path : String) -> String {
  relative_posix(lexical_normalize(abs_path), self.root)
}

///|
/// First 8 KiB of `bytes` contain a NUL byte.
pub fn is_binary_bytes(bytes : BytesView) -> Bool {
  let limit = if bytes.length() < BINARY_PROBE_LIMIT {
    bytes.length()
  } else {
    BINARY_PROBE_LIMIT
  }
  for i = 0; i < limit; i = i + 1 {
    if bytes[i] == b'\x00' {
      return true
    }
  }
  false
}

///|
/// Read a sandboxed file after checking its size.
pub fn PathSandbox::read_bytes(
  self : PathSandbox,
  path : String,
) -> Bytes raise @tx.TxError {
  let canonical = self.resolve(path)
  let size = file_size_bytes(canonical)
  if size > self.max_file_bytes {
    raise @tx.TxError::IoFailed(
      path=path,
      detail="file exceeds the " +
      self.max_file_bytes.to_string() +
      " byte sandbox limit",
    )
  }
  read_file_bytes(canonical)
}

///|
/// Like `read_bytes`, but returns `None` when the payload is binary.
pub fn PathSandbox::read_source(
  self : PathSandbox,
  path : String,
) -> Bytes? raise @tx.TxError {
  let bytes = self.read_bytes(path)
  if is_binary_bytes(bytes[:]) {
    None
  } else {
    Some(bytes)
  }
}

///|
/// Write through the sandbox with an atomic temp-file-and-rename.
pub fn PathSandbox::write_bytes(
  self : PathSandbox,
  path : String,
  bytes : Bytes,
  nonce : String,
) -> Unit raise @tx.TxError {
  let canonical = self.resolve(path)
  atomic_write_file(canonical, bytes, nonce)
}
