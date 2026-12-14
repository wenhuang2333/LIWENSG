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
/// A fresh engine with the pure MoonBit frontend registered.
fn quickstart_engine() -> @engine.Engine {
  let engine = @engine.Engine::new()
  engine.register_frontend(@liwensg_moonbit.MoonBitFrontend::new())
  engine
}

///|
fn section(title : String) -> Unit {
  println("")
  println(
    "────────────────────────────────────────────────────────────",
  )
  println(" " + title)
  println(
    "────────────────────────────────────────────────────────────",
  )
}

// ---------------------------------------------------------------------------
// 1. One-round nested rewrite + Patience unified diff
// ---------------------------------------------------------------------------

///|
/// Rewrite every `$A + $B` into `add($A, $B)`. Because the interval
/// containment forest composes overlapping candidates in a single pass, the
/// left-nested expression `a + b + c` becomes `add(add(a, b), c)` in one
/// iteration rather than needing a fixpoint round per nesting level.
pub fn nested_rewrite() -> (String, String, Int32) {
  let engine = quickstart_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="$A + $B",
    rewrite="add($A, $B)",
  ) catch {
    err => abort("compile_pattern failed: " + Show::to_string(err))
  }
  let source = "fn f(a, b, c) { a + b + c }\n"
  let outcome = engine.rewrite_bytes(
    lang=@cst.LangId::MoonBit,
    source=@utf8.encode(source),
    rules=[rule],
  ) catch {
    err => abort("rewrite_bytes failed: " + Show::to_string(err))
  }
  let output = @utf8.decode_lossy(outcome.output_bytes)
  let diff = @diff_render.render_unified_diff("demo.mbt", source, output)
  (output, diff, outcome.iterations)
}

// ---------------------------------------------------------------------------
// 2. Tier 1 syntax-conserving bisection self-healing
// ---------------------------------------------------------------------------

///|
/// Migrate `init($X)` to `let $X = 0`. Four calls are syntactically valid; the
/// `init(1 + 2)` call would become `let 1 + 2 = 0`, which does not parse. The
/// Tier 1 delta-debugging bisection keeps the four valid migrations and
/// isolates (rejects) exactly the one syntax-breaking call.
fn tier1_outcome() -> @rewriter.RewriteOutcome {
  let engine = quickstart_engine()
  let rule = engine.compile_pattern(
    lang=@cst.LangId::MoonBit,
    pattern="init($X)",
    rewrite="let $X = 0",
  ) catch {
    err => abort("compile_pattern failed: " + Show::to_string(err))
  }
  let source = "fn demo() {\n  init(alpha)\n  init(beta)\n  init(1 + 2)\n  init(gamma)\n  init(delta)\n}\n"
  // A single fixpoint round is enough: the bisection resolves the whole batch
  // locally. Re-running would retry (and re-report) the same rejected call.
  let config : @rewriter.FixpointConfig = {
    ..@rewriter.FixpointConfig::default(),
    max_iterations: 1,
  }
  engine.rewrite_bytes(
    lang=@cst.LangId::MoonBit,
    source=@utf8.encode(source),
    rules=[rule],
    config~,
  ) catch {
    err => abort("rewrite_bytes failed: " + Show::to_string(err))
  }
}

///|
pub fn tier1_bisection() -> (String, Int32, Int32) {
  let outcome = tier1_outcome()
  let output = @utf8.decode_lossy(outcome.output_bytes)
  (
    output,
    outcome.applied_edits.length().to_int(),
    outcome.rejected_edits.length().to_int(),
  )
}

///|
/// Re-run the same migration and return the rejection evidence for display.
pub fn tier1_rejections() -> Array[@tx.RejectedEditInfo] {
  tier1_outcome().rejected_edits
}

// ---------------------------------------------------------------------------
// 3. Built-in MoonBit 1.0 rule pack + PatchCertificate + rollback
// ---------------------------------------------------------------------------

///|
/// Result of the certificate demo, surfaced to both `main` and the test.
pub(all) struct CertificateDemo {
  schema_version : String
  engine_version : String
  tx_id : String
  entries : Int32
  applied : Int32
  rejected : Int32
  before_hash : String
  after_hash : String
  rollback_ok : Bool
  diff : String
}

///|
pub fn certificate_demo() -> CertificateDemo {
  let engine = quickstart_engine()
  // Resolve the canonical name to the 17 compiled configurations, then compile
  // each one against the MoonBit frontend.
  let configs = match
    @liwensg_rulesets.lookup_builtin_ruleset(
      @liwensg_rulesets.BUILTIN_MOONBIT_1_0,
    ) {
    Some(value) => value
    None => abort("builtin:moonbit-1.0 is missing")
  }
  let rules = Array()
  for config in configs {
    rules.push(
      engine.compile_rule(config) catch {
        err =>
          abort(
            "compile_rule failed for " + config.id + ": " + Show::to_string(err),
          )
      },
    )
  }
  let source = "#derive(Eq, Show)\nstruct User {\n  name : String\n}\n\nfn f(xs) {\n  let a = Array::new(capacity=4)\n  let ok = not(xs.length() == 0)\n  let b = xs |> fn(v) { v }\n}\n"
  let original = @utf8.encode(source)
  let prepared = engine.preview_transaction(
    workspace_root="/tmp/liwensg-quickstart",
    files=[(@cst.LangId::MoonBit, "migrate.mbt", original)],
    rules~,
  ) catch {
    err => abort("preview_transaction failed: " + Show::to_string(err))
  }
  let certificate = prepared.certificate
  let entry = certificate.entries[0]
  let staged = match prepared.staged_bytes().get("migrate.mbt") {
    Some(value) => value
    None => abort("missing staged bytes")
  }
  // The reverse hunks point at the *new* coordinate space and carry the
  // original bytes; applying them must restore the input bit-for-bit.
  let restored = @tx.apply_reverse_hunks(staged, entry.reverse_hunks) catch {
    err => abort("apply_reverse_hunks failed: " + Show::to_string(err))
  }
  {
    schema_version: certificate.schema_version,
    engine_version: certificate.engine_version,
    tx_id: certificate.tx_id,
    entries: certificate.entries.length().to_int(),
    applied: entry.applied_count.to_int(),
    rejected: entry.rejected_edits.length(),
    before_hash: entry.before_hash,
    after_hash: entry.after_hash,
    rollback_ok: restored == original,
    diff: entry.unified_diff,
  }
}

// ---------------------------------------------------------------------------
// main
// ---------------------------------------------------------------------------

///|
fn main {
  section("1 · One-round nested rewrite + Patience unified diff")
  let (nested_output, nested_diff, iterations) = nested_rewrite()
  println("input : fn f(a, b, c) { a + b + c }")
  println("output: " + nested_output)
  println("fixpoint iterations: " + iterations.to_string() + " (one round)")
  println("")
  println(nested_diff)

  section("2 · Tier 1 syntax-conserving bisection self-healing")
  let (tier1_output, applied, rejected) = tier1_bisection()
  println("output:")
  println(tier1_output)
  println("applied edits : " + applied.to_string() + " (valid calls migrated)")
  println("rejected edits: " + rejected.to_string() + " (isolated by Tier 1)")
  for info in tier1_rejections() {
    println(
      "  ⛔ " +
      info.tier.name() +
      ": " +
      info.original_snippet +
      " → " +
      info.attempted_snippet +
      " (" +
      info.reason +
      ")",
    )
  }

  section("3 · builtin:moonbit-1.0 + PatchCertificate + bit-exact rollback")
  let demo = certificate_demo()
  println("ruleset        : " + @liwensg_rulesets.BUILTIN_MOONBIT_1_0)
  println(
    "certificate    : " +
    demo.schema_version +
    " (engine " +
    demo.engine_version +
    ")",
  )
  println("tx id          : " + demo.tx_id)
  println("files          : " + demo.entries.to_string())
  println(
    "applied/rejected: " +
    demo.applied.to_string() +
    " / " +
    demo.rejected.to_string(),
  )
  println("before hash     : " + demo.before_hash)
  println("after hash      : " + demo.after_hash)
  println("")
  println(demo.diff)
  println("ReverseByteHunk rollback bit-exact: " + demo.rollback_ok.to_string())
  println("")
  println("done ✓")
}
