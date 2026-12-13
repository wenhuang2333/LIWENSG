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
/// Directory that holds write-ahead certificates, relative to the workspace
/// root: `.liwensg/certs`.
pub const TX_STORE_DIR : String = ".liwensg/certs"

///|
pub struct CommitResult {
  tx_id : String
  files_written : Int32
  certificate_path : String
  new_hashes : Map[String, String]
}

///|
pub struct RollbackResult {
  tx_id : String
  files_restored : Int32
  verified : Bool
  restored_files : Array[String]
  verified_hashes : Map[String, String]
}

///|
/// Write-ahead certificate store plus guard-enforcing commit/rollback engine.
///
/// Commit ordering is deliberately conservative:
///   1. reject unacknowledged Tier 1 / Tier 2 rejections
///   2. verify every pre-edit hash before touching the disk (optimistic lock)
///   3. persist the certificate first (write-ahead log)
///   4. atomically replace each staged file, restoring originals on failure
pub struct TxStore {
  sandbox : PathSandbox
}

///|
pub fn TxStore::new(root : String) -> TxStore raise @tx.TxError {
  { sandbox: PathSandbox::new(root) }
}

///|
pub fn TxStore::root(self : TxStore) -> String {
  self.sandbox.root()
}

///|
pub fn TxStore::cert_dir(self : TxStore) -> String {
  path_join(self.sandbox.root(), TX_STORE_DIR)
}

///|
pub fn TxStore::certificate_path(self : TxStore, tx_id : String) -> String {
  path_join(self.cert_dir(), tx_id + ".json")
}

///|
fn commit_nonce(tx_id : String) -> String {
  tx_id + "-" + now_nanos().to_string()
}

///|
fn count_rejections(certificate : @tx.PatchCertificate) -> Int32 {
  let mut count = 0
  for entry in certificate.entries {
    count = count + entry.rejected_edits.length()
  }
  count.to_int()
}

///|
fn hash_bytes(bytes : Bytes) -> String {
  @hash.to_hex16(@hash.xxh64(bytes[:]))
}

///|
/// Commit a prepared transaction.
///
/// `allow_partial_on_reject` is the explicit human acknowledgement that some
/// matched edits were rejected by the syntax / type guards. Without it, any
/// recorded rejection aborts the commit with `UnacknowledgedRejections`.
///
/// When `expected_hashes` is supplied, every certificate entry must also have a
/// matching pre-edit hash in the map; this is the multi-file optimistic-lock
/// contract used by the MCP transport. A missing entry is treated as a stale
/// conflict, never as an implicit wildcard.
///
/// `extra_cert_path` copies the same certificate JSON to an additional location
/// (for example `.liwensg/certs/<tx_id>.json` is always written, while the CLI
/// `--cert <PATH>` flag asks for a second export).
pub fn TxStore::commit(
  self : TxStore,
  prepared : @tx.PreparedTx,
  allow_partial_on_reject? : Bool = false,
  expected_hashes? : Map[String, String],
  extra_cert_path? : String,
) -> CommitResult raise @tx.TxError {
  let certificate = prepared.certificate
  // Guard 1: every rejection must be explicitly acknowledged.
  let rejected = count_rejections(certificate)
  if rejected > 0 && !allow_partial_on_reject {
    raise @tx.TxError::UnacknowledgedRejections(count=rejected)
  }
  // Guard 2: full optimistic lock. Nothing has been written yet, so a stale
  // workspace aborts with zero side effects.
  let stale : Array[String] = Array()
  for entry in certificate.entries {
    let abs = self.sandbox.resolve(entry.path)
    let actual = if file_exists(abs) {
      hash_bytes(read_file_bytes(abs))
    } else {
      ""
    }
    let mut matches_expectation = true
    match expected_hashes {
      Some(expectation) =>
        matches_expectation = match expectation.get(entry.path) {
          Some(value) => value == entry.before_hash
          None => false
        }
      None => ()
    }
    if actual != entry.before_hash || !matches_expectation {
      stale.push(entry.path)
    }
  }
  if !stale.is_empty() {
    raise @tx.TxError::StaleFileConflict(paths=stale)
  }
  // Guard 3: write-ahead certificate before mutating any source file.
  ensure_dir(self.cert_dir())
  let cert_path = self.certificate_path(certificate.tx_id)
  let cert_text = certificate.to_json_string(indent=2)
  atomic_write_text(cert_path, cert_text, commit_nonce(certificate.tx_id))
  match extra_cert_path {
    Some(path) =>
      atomic_write_text(
        path,
        cert_text,
        "extra-" + commit_nonce(certificate.tx_id),
      )
    None => ()
  }
  // Guard 4: atomic multi-file apply with rollback of already-written files.
  let staged = prepared.staged_bytes()
  let written : Array[(String, Bytes)] = Array()
  let mut failure : String? = None
  let mut files_written : Int32 = 0
  for entry in certificate.entries {
    if failure is None {
      match staged.get(entry.path) {
        Some(bytes) => {
          let resolved : String? = try {
            Some(self.sandbox.resolve(entry.path))
          } catch {
            err => {
              failure = Some(Show::to_string(err))
              None
            }
          }
          match resolved {
            Some(abs) => {
              let original : Bytes? = try {
                Some(read_file_bytes(abs))
              } catch {
                err => {
                  failure = Some(Show::to_string(err))
                  None
                }
              }
              match original {
                Some(original_bytes) => {
                  atomic_write_file(abs, bytes, commit_nonce(certificate.tx_id)) catch {
                    err => failure = Some(Show::to_string(err))
                  }
                  if failure is None {
                    written.push((abs, original_bytes))
                    files_written = files_written + 1
                  }
                }
                None => ()
              }
            }
            None => ()
          }
        }
        None => ()
      }
    }
  }
  match failure {
    Some(detail) => {
      for pair in written {
        atomic_write_file(pair.0, pair.1, commit_nonce(certificate.tx_id)) catch {
          _ => ()
        }
      }
      raise @tx.TxError::IoFailed(
        path=certificate.tx_id,
        detail="commit aborted and restored: " + detail,
      )
    }
    None => ()
  }
  { tx_id: certificate.tx_id, files_written, certificate_path: cert_path, new_hashes: new_hashes_for(certificate) }
}

///|
/// Post-commit hash snapshot, derived from the certificate's `after_hash`.
fn new_hashes_for(certificate : @tx.PatchCertificate) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  for entry in certificate.entries {
    out.set(entry.path, entry.after_hash)
  }
  out
}

///|
fn TxStore::resolve_certificate_path(self : TxStore, id_or_path : String) -> String {
  if id_or_path.contains("/") || id_or_path.has_suffix(".json") {
    id_or_path
  } else {
    self.certificate_path(id_or_path)
  }
}

///|
pub fn TxStore::load_certificate(
  self : TxStore,
  id_or_path : String,
) -> @tx.PatchCertificate raise @tx.TxError {
  let cert_path = self.resolve_certificate_path(id_or_path)
  if !file_exists(cert_path) {
    raise @tx.TxError::TxNotFoundOrExpired(id_or_path)
  }
  let text = read_text_file(cert_path)
  @tx.parse_certificate_json(text[:])
}

///|
fn TxStore::rollback_certificate(
  self : TxStore,
  certificate : @tx.PatchCertificate,
  force : Bool,
) -> RollbackResult raise @tx.TxError {
  let mut restored : Int32 = 0
  let restored_files : Array[String] = Array()
  let verified_hashes : Map[String, String] = Map([])
  let nonce = commit_nonce(certificate.tx_id)
  for entry in certificate.entries {
    let abs = self.sandbox.resolve(entry.path)
    if !file_exists(abs) {
      raise @tx.TxError::IoFailed(
        path=entry.path,
        detail="cannot roll back a missing file",
      )
    }
    let current = read_file_bytes(abs)
    if !force {
      let actual = hash_bytes(current)
      if actual != entry.after_hash {
        raise @tx.TxError::HashMismatchOnRollback(
          path=entry.path,
          expected=entry.after_hash,
          actual~,
        )
      }
    }
    let restored_bytes = @tx.apply_reverse_hunks(current, entry.reverse_hunks)
    let before_actual = hash_bytes(restored_bytes)
    if before_actual != entry.before_hash {
      raise @tx.TxError::HashMismatchOnRollback(
        path=entry.path,
        expected=entry.before_hash,
        actual=before_actual,
      )
    }
    atomic_write_file(abs, restored_bytes, nonce)
    restored = restored + 1
    restored_files.push(entry.path)
    verified_hashes.set(entry.path, entry.before_hash)
  }
  {
    tx_id: certificate.tx_id,
    files_restored: restored,
    verified: true,
    restored_files,
    verified_hashes,
  }
}

///|
/// Roll back by `tx_id` (looked up under `.liwensg/certs`) or by an explicit
/// certificate path.
pub fn TxStore::rollback(
  self : TxStore,
  id_or_path : String,
  force? : Bool = false,
) -> RollbackResult raise @tx.TxError {
  let certificate = self.load_certificate(id_or_path)
  self.rollback_certificate(certificate, force)
}

///|
/// List all certificate ids currently stored, sorted for determinism.
pub fn TxStore::list_certificates(self : TxStore) -> Array[String] raise @tx.TxError {
  let dir = self.cert_dir()
  let out : Array[String] = Array()
  if !file_exists(dir) {
    return out
  }
  for name in list_dir(dir) {
    if name.has_suffix(".json") {
      out.push(name[0:name.length() - 5].to_owned())
    }
  }
  out.sort()
  out
}
