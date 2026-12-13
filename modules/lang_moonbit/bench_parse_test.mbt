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
// Bench 1 — MoonBit parser + untyped_cst lowering throughput.
// ---------------------------------------------------------------------------

///|
fn bench_mbt_source(functions : Int32) -> String {
  let builder = StringBuilder()
  for i in 0..<functions {
    let name = "fn" + i.to_string()
    builder.write_string("fn ")
    builder.write_string(name)
    builder.write_string(
      "(a : Int, b : Int) -> Int {\n  let x = a + b\n  let y = ",
    )
    builder.write_string(name)
    builder.write_string("(x, a)\n  x + y\n}\n\n")
  }
  builder.to_string()
}

///|
test "Bench 1: MoonBit lowering throughput" (it : @bench.T) {
  let fe = @liwensg_moonbit.MoonBitFrontend::new()
  let bytes = @utf8.encode(bench_mbt_source(600))
  let tree = fe.parse_source(bytes) catch { _ => abort("parse") }
  assert_eq(tree.error_count(), 0)
  it.bench(name="moonbit-lowering", fn() {
    let parsed = fe.parse_source(bytes) catch { _ => abort("parse") }
    it.keep(parsed)
  })
}
