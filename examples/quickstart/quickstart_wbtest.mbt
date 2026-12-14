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
test "quickstart whitebox: the engine registers the MoonBit frontend" {
  let engine = quickstart_engine()
  assert_true(engine.has_language(@cst.LangId::MoonBit))
  assert_false(engine.has_language(@cst.LangId::TypeScript))
}

///|
test "quickstart 1: nested add rewrite converges in one round" {
  let (output, diff, iterations) = nested_rewrite()
  assert_eq(output, "fn f(a, b, c) { add(add(a, b), c) }\n")
  assert_eq(iterations, 1)
  assert_true(diff.contains("-fn f(a, b, c) { a + b + c }"))
  assert_true(diff.contains("+fn f(a, b, c) { add(add(a, b), c) }"))
}

///|
test "quickstart 2: Tier 1 bisection keeps valid calls and rejects the bad one" {
  let (output, applied, rejected) = tier1_bisection()
  assert_eq(applied, 4)
  assert_eq(rejected, 1)
  assert_true(output.contains("let alpha = 0"))
  assert_true(output.contains("let beta = 0"))
  assert_true(output.contains("let gamma = 0"))
  assert_true(output.contains("let delta = 0"))
  // The syntax-breaking call is left untouched.
  assert_true(output.contains("init(1 + 2)"))
  assert_false(output.contains("let 1 + 2 = 0"))
  let rejections = tier1_rejections()
  assert_eq(rejections.length(), 1)
  assert_eq(rejections[0].tier.name(), "Tier1Syntax")
  assert_eq(rejections[0].original_snippet, "init(1 + 2)")
}

///|
test "quickstart 3: builtin ruleset certificate rolls back bit-exactly" {
  let demo = certificate_demo()
  assert_eq(demo.schema_version, "liwensg.cert/v1")
  assert_eq(demo.engine_version, "0.1.0")
  assert_true(demo.tx_id.has_prefix("tx-"))
  assert_eq(demo.entries, 1)
  assert_true(demo.applied > 0)
  assert_eq(demo.before_hash.length(), 16)
  assert_eq(demo.after_hash.length(), 16)
  assert_false(demo.diff == "")
  // PatchCertificate -> ReverseByteHunk -> original bytes.
  assert_true(demo.rollback_ok)
}
