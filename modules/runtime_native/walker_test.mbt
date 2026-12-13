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
fn walker_temp_root(tag : String) -> String {
  "/tmp/liwensg_" + tag + "_" + @liwensg_native.now_nanos().to_string()
}

///|
fn walker_write(path : String, text : String) -> Unit raise @tx.TxError {
  @liwensg_native.atomic_write_text(path, text, "test-" + @liwensg_native.now_nanos().to_string())
}

///|
fn walker_paths(walker : @liwensg_native.WorkspaceWalker) -> Array[String] {
  let out : Array[String] = Array()
  let files = walker.walk() catch {
    _ => abort("walk failed")
  }
  for file in files {
    out.push(file.path)
  }
  out
}

///|
test "glob matcher handles star, double-star, classes and escapes" {
  assert_true(@liwensg_native.glob_match("*.mbt", "a.mbt"))
  assert_true(!@liwensg_native.glob_match("*.mbt", "sub/a.mbt"))
  assert_true(@liwensg_native.glob_match("**/*.mbt", "sub/deep/a.mbt"))
  assert_true(@liwensg_native.glob_match("a?c", "abc"))
  assert_true(!@liwensg_native.glob_match("a?c", "a/c"))
  assert_true(@liwensg_native.glob_match("[a-c]x", "bx"))
  assert_true(!@liwensg_native.glob_match("[!a-c]x", "bx"))
  assert_true(@liwensg_native.glob_match("a\\*b", "a*b"))
  assert_true(@liwensg_native.glob_match_path("*.mbt", "sub/a.mbt"))
  assert_true(@liwensg_native.glob_match_path("sub/**", "sub/a.mbt"))
}

///|
fn make_walker_fixture(root : String) -> Unit raise @tx.TxError {
  @liwensg_native.ensure_dir(@liwensg_native.path_join(root, ".git"))
  @liwensg_native.ensure_dir(@liwensg_native.path_join(root, "_build"))
  @liwensg_native.ensure_dir(@liwensg_native.path_join(root, "build"))
  @liwensg_native.ensure_dir(@liwensg_native.path_join(root, "node_modules"))
  @liwensg_native.ensure_dir(@liwensg_native.path_join(root, "sub"))
  walker_write(
    @liwensg_native.path_join(root, ".gitignore"),
    "*.log\n!keep.log\nbuild/\n",
  )
  walker_write(@liwensg_native.path_join(root, ".git/config"), "ignored")
  walker_write(@liwensg_native.path_join(root, "a.mbt"), "fn a() {}\n")
  walker_write(@liwensg_native.path_join(root, "x.log"), "drop")
  walker_write(@liwensg_native.path_join(root, "keep.log"), "keep")
  walker_write(@liwensg_native.path_join(root, "_build/e.mbt"), "fn e() {}\n")
  walker_write(@liwensg_native.path_join(root, "build/c.mbt"), "fn c() {}\n")
  walker_write(@liwensg_native.path_join(root, "node_modules/d.js"), "module.exports = 1\n")
  walker_write(@liwensg_native.path_join(root, "sub/b.mbt"), "fn b() {}\n")
}

///|
test "walker honours gitignore and default ignores" {
  let root = walker_temp_root("walker")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer {
    @liwensg_native.remove_dir_all(root)
  }
  make_walker_fixture(root) catch {
    _ => abort("fixture failed")
  }
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let options : @liwensg_native.WalkOptions = {
    ..@liwensg_native.WalkOptions::default(),
    include_globs: ["*.mbt"],
  }
  let walker = @liwensg_native.WorkspaceWalker::new(sandbox, options=options)
  let paths = walker_paths(walker)
  assert_eq(paths.join(","), "a.mbt,sub/b.mbt")
}

///|
test "walker --no-ignore keeps build and node_modules contents" {
  let root = walker_temp_root("walker_noignore")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer {
    @liwensg_native.remove_dir_all(root)
  }
  make_walker_fixture(root) catch {
    _ => abort("fixture failed")
  }
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let options : @liwensg_native.WalkOptions = {
    ..@liwensg_native.WalkOptions::default(),
    respect_gitignore: false,
    use_default_ignores: false,
    include_globs: ["*.mbt"],
  }
  let walker = @liwensg_native.WorkspaceWalker::new(sandbox, options=options)
  let paths = walker_paths(walker)
  assert_eq(
    paths.join(","),
    "_build/e.mbt,a.mbt,build/c.mbt,sub/b.mbt",
  )
}

///|
test "walker exclude globs prune matched subtrees" {
  let root = walker_temp_root("walker_exclude")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer {
    @liwensg_native.remove_dir_all(root)
  }
  make_walker_fixture(root) catch {
    _ => abort("fixture failed")
  }
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let options : @liwensg_native.WalkOptions = {
    ..@liwensg_native.WalkOptions::default(),
    include_globs: ["*.mbt"],
    exclude_globs: ["sub/**"],
  }
  let walker = @liwensg_native.WorkspaceWalker::new(sandbox, options=options)
  assert_eq(walker_paths(walker).join(","), "a.mbt")
}

///|
test "walker collect_sources skips binary files" {
  let root = walker_temp_root("walker_binary")
  @liwensg_native.ensure_dir(root) catch {
    _ => abort("ensure_dir failed")
  }
  defer {
    @liwensg_native.remove_dir_all(root)
  }
  walker_write(@liwensg_native.path_join(root, "a.mbt"), "fn a() {}\n") catch {
    _ => abort("write failed")
  }
  write_test_file(
    @liwensg_native.path_join(root, "blob.bin"),
    Bytes::from_array([b'a', b'\x00', b'b']),
  ) catch {
    _ => abort("write failed")
  }
  let sandbox = @liwensg_native.PathSandbox::new(root) catch {
    _ => abort("sandbox init failed")
  }
  let walker = @liwensg_native.WorkspaceWalker::new(sandbox)
  let sources = walker.collect_sources() catch {
    _ => abort("collect_sources failed")
  }
  assert_eq(sources.length(), 1)
  assert_eq(sources[0].0, "a.mbt")
}
