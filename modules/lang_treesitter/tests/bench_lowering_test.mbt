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
// Bench 1 — lowering throughput for the Tree-sitter frontends.
//
// `moon bench --release --target native`
// The reported ns/op is one full parse + iterative CST lowering; byte counts
// are known from the source length so MB/s can be derived directly.
// ---------------------------------------------------------------------------

///|
fn bench_ts_source(functions : Int32) -> String {
  let builder = StringBuilder()
  for i in 0..<functions {
    let name = "fn" + i.to_string()
    builder.write_string("export function ")
    builder.write_string(name)
    builder.write_string(
      "(a: number, b: number): number {\n  const x = a + b;\n  const y = ",
    )
    builder.write_string(name)
    builder.write_string("(x, a);\n  return y;\n}\n\n")
  }
  builder.to_string()
}

///|
fn bench_py_source(functions : Int32) -> String {
  let builder = StringBuilder()
  for i in 0..<functions {
    let name = "fn" + i.to_string()
    builder.write_string("def ")
    builder.write_string(name)
    builder.write_string("(a, b):\n    x = a + b\n    y = ")
    builder.write_string(name)
    builder.write_string("(x, a)\n    return y\n\n")
  }
  builder.to_string()
}

///|
fn bench_rs_source(functions : Int32) -> String {
  let builder = StringBuilder()
  for i in 0..<functions {
    let name = "fn" + i.to_string()
    builder.write_string("pub fn ")
    builder.write_string(name)
    builder.write_string(
      "(a: i32, b: i32) -> i32 {\n    let x = a + b;\n    let y = ",
    )
    builder.write_string(name)
    builder.write_string("(x, a);\n    y\n}\n\n")
  }
  builder.to_string()
}

///|
test "Bench 1: TypeScript lowering throughput" (it : @bench.T) {
  let fe = @lang_ts.TypeScriptFrontend::new() catch {
    _ => abort("ts frontend")
  }
  let bytes = @utf8.encode(bench_ts_source(600))
  let tree = @cst.FrontendAdapter::parse(fe, bytes) catch {
    _ => abort("parse")
  }
  assert_eq(tree.error_count(), 0)
  it.bench(name="ts-lowering", fn() {
    let parsed = @cst.FrontendAdapter::parse(fe, bytes) catch {
      _ => abort("parse")
    }
    it.keep(parsed)
  })
}

///|
test "Bench 1: Python lowering throughput" (it : @bench.T) {
  let fe = @lang_python.PythonFrontend::new() catch {
    _ => abort("py frontend")
  }
  let bytes = @utf8.encode(bench_py_source(600))
  let tree = @cst.FrontendAdapter::parse(fe, bytes) catch {
    _ => abort("parse")
  }
  assert_eq(tree.error_count(), 0)
  it.bench(name="python-lowering", fn() {
    let parsed = @cst.FrontendAdapter::parse(fe, bytes) catch {
      _ => abort("parse")
    }
    it.keep(parsed)
  })
}

///|
test "Bench 1: Rust lowering throughput" (it : @bench.T) {
  let fe = @lang_rust.RustFrontend::new() catch { _ => abort("rust frontend") }
  let bytes = @utf8.encode(bench_rs_source(600))
  let tree = @cst.FrontendAdapter::parse(fe, bytes) catch {
    _ => abort("parse")
  }
  assert_eq(tree.error_count(), 0)
  it.bench(name="rust-lowering", fn() {
    let parsed = @cst.FrontendAdapter::parse(fe, bytes) catch {
      _ => abort("parse")
    }
    it.keep(parsed)
  })
}
