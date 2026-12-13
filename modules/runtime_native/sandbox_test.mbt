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
fn sandbox_temp_root(tag : String) -> String {
  "/tmp/liwensg_" + tag + "_" + @liwensg_native.now_nanos().to_string()
}

///|
fn write_test_file(path : String, bytes : Bytes) -> Unit raise @tx.TxError {
  @liwensg_native.atomic_write_file(
    path,
    bytes,
    "test-" + @liwensg_native.now_nanos().to_string(),
  )
}

///|
test "path sandbox resolves inside and rejects escapes" {
  let root = sandbox_temp_root("sandbox")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer @liwensg_native.remove_dir_all(root)
  write_test_file(
    @liwensg_native.path_join(root, "a.mbt"),
    @utf8.encode("fn f() {}\n"),
  ) catch {
    _ => abort("write failed")
  }
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let inside = sandbox.resolve("a.mbt") catch {
    _ => abort("resolve inside failed")
  }
  assert_true(inside.has_suffix("/a.mbt"))
  assert_eq(sandbox.relative(inside), "a.mbt")
  let escaped = try {
    let _ = sandbox.resolve("../escape.mbt")
    false
  } catch {
    @tx.TxError::SandboxViolation(_) => true
    _ => false
  }
  assert_true(escaped)
  let absolute_escape = try {
    let _ = sandbox.resolve("/etc/hosts")
    false
  } catch {
    @tx.TxError::SandboxViolation(_) => true
    _ => false
  }
  assert_true(absolute_escape)
}

///|
test "path sandbox rejects .git components" {
  let root = sandbox_temp_root("sandbox_git")
  @liwensg_native.ensure_dir(@liwensg_native.path_join(root, ".git")) catch {
    _ => abort("ensure_dir failed")
  }
  defer @liwensg_native.remove_dir_all(root)
  write_test_file(
    @liwensg_native.path_join(root, ".git/config"),
    @utf8.encode("x"),
  ) catch {
    _ => abort("write failed")
  }
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let rejected = try {
    let _ = sandbox.resolve(".git/config")
    false
  } catch {
    @tx.TxError::SandboxViolation(_) => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "path sandbox detects binary payloads and enforces max size" {
  let root = sandbox_temp_root("sandbox_binary")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer @liwensg_native.remove_dir_all(root)
  let binary : Bytes = Bytes::from_array([b'a', b'b', b'\x00', b'c'])
  write_test_file(@liwensg_native.path_join(root, "blob.bin"), binary) catch {
    _ => abort("write failed")
  }
  write_test_file(
    @liwensg_native.path_join(root, "big.txt"),
    @utf8.encode("0123456789"),
  ) catch {
    _ => abort("write failed")
  }
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let source = sandbox.read_source("blob.bin") catch {
    _ => abort("read failed")
  }
  assert_true(source is None)
  let too_big = try {
    let strict = @liwensg_native.PathSandbox::new(root, max_file_bytes=4) catch {
      _ => abort("sandbox init failed")
    }
    let _ = strict.read_bytes("big.txt")
    false
  } catch {
    @tx.TxError::IoFailed(path~, detail~) => {
      let _ = path
      let _ = detail
      true
    }
    _ => false
  }
  assert_true(too_big)
}

///|
test "atomic file write leaves no temporary files" {
  let root = sandbox_temp_root("atomic")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer @liwensg_native.remove_dir_all(root)
  let target = @liwensg_native.path_join(root, "nested/out.txt")
  @liwensg_native.atomic_write_text(target, "hello", "n1") catch {
    _ => abort("atomic write failed")
  }
  assert_eq(@liwensg_native.read_text_file(target) catch { _ => "" }, "hello")
  let names = @liwensg_native.list_dir(
    @liwensg_native.path_join(root, "nested"),
  ) catch {
    _ => abort("list_dir failed")
  }
  assert_eq(names.length(), 1)
  assert_eq(names[0], "out.txt")
}
