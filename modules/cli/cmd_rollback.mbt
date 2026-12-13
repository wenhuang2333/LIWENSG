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
fn rollback_target(root : String, id : String) -> String {
  let looks_like_path = id.contains("/") || id.has_suffix(".json")
  if !looks_like_path {
    id
  } else if @liwensg_native.path_is_absolute(id) {
    @liwensg_native.lexical_normalize(id)
  } else {
    @liwensg_native.lexical_normalize(@liwensg_native.path_join(root, id))
  }
}

///|
fn render_rollback(result : @liwensg_native.RollbackResult) -> String {
  let buf = StringBuilder()
  buf.write_string("rolled back tx ")
  buf.write_string(result.tx_id)
  buf.write_string(" (")
  buf.write_string(result.files_restored.to_string())
  buf.write_string(" file(s))\n")
  for file in result.restored_files {
    buf.write_string("  restored ")
    buf.write_string(file)
    match result.verified_hashes.get(file) {
      Some(hash) => {
        buf.write_string(" -> ")
        buf.write_string(hash)
      }
      None => ()
    }
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
pub fn cmd_rollback(args : CliArgs, root : String) -> CliOutcome {
  let id = match args.tx_id {
    Some(value) => value
    None => return fail_out(2, "liwensg: " + usage_for("rollback"))
  }
  let store = @liwensg_native.TxStore::new(root) catch {
    e => return fail_out(2, "liwensg: " + Show::to_string(e))
  }
  let target = rollback_target(root, id)
  let result = store.rollback(target, force=args.force) catch {
    @tx.TxError::TxNotFoundOrExpired(value) =>
      return fail_out(
        2,
        "liwensg: transaction not found or expired: " + value,
      )
    @tx.TxError::HashMismatchOnRollback(path~, expected~, actual~) =>
      return outcome(
        3,
        "",
        "liwensg: hash mismatch on rollback for " +
        path +
        ": expected " +
        expected +
        ", actual " +
        actual +
        " (use --force to override)\n",
      )
    e => return fail_out(2, "liwensg: " + Show::to_string(e))
  }
  ok_out(render_rollback(result))
}
