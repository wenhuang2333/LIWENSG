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
fn test_frontend() -> @liwensg_moonbit.MoonBitFrontend {
  @liwensg_moonbit.MoonBitFrontend::new()
}

///|
fn compile_rule(
  fe : @liwensg_moonbit.MoonBitFrontend,
  cfg : @rule.RuleConfig,
) -> @matcher.CompiledRule {
  @matcher.compile_rule(fe, cfg) catch {
    err => abort("compile failed for " + cfg.id + ": " + Show::to_string(err))
  }
}

///|
fn parse_source(
  fe : @liwensg_moonbit.MoonBitFrontend,
  source : String,
) -> @cst.CstTree {
  fe.parse_source(@utf8.encode(source)) catch {
    err => abort("parse failed: " + Show::to_string(err))
  }
}

///|
fn match_count(
  fe : @liwensg_moonbit.MoonBitFrontend,
  rule : @matcher.CompiledRule,
  source : String,
) -> Int {
  let tree = parse_source(fe, source)
  @matcher.match_all_rules(tree, [rule]).length()
}

///|
fn rewrite_source(
  fe : @liwensg_moonbit.MoonBitFrontend,
  rule : @matcher.CompiledRule,
  source : String,
) -> String {
  let outcome = @rewriter.rewrite_fixpoint(
    fe,
    @utf8.encode(source),
    [rule],
    @rewriter.FixpointConfig::default(),
  ) catch {
    err => abort("rewrite failed: " + Show::to_string(err))
  }
  @utf8.decode_lossy(outcome.output_bytes)
}

///|
fn find_config(
  configs : Array[@rule.RuleConfig],
  id : String,
) -> @rule.RuleConfig {
  for cfg in configs {
    if cfg.id == id {
      return cfg
    }
  }
  abort("missing builtin rule: " + id)
}

///|
test "every builtin MoonBit 1.0 rule compiles against the real frontend" {
  let fe = test_frontend()
  let rules = @liwensg_rulesets.builtin_moonbit_1_0_rules()
  assert_eq(rules.length(), 17)
  for cfg in rules {
    let _ = compile_rule(fe, cfg)
  }
}

///|
test "all 16 built-in rules pass every valid/invalid fixture" {
  let fe = test_frontend()
  let configs = @liwensg_rulesets.builtin_moonbit_1_0_rules()
  let cases = @liwensg_rulesets.builtin_moonbit_1_0_test_cases()
  assert_eq(cases.length(), configs.length())
  for tc in cases {
    let cfg = find_config(configs, tc.rule_id)
    let rule = compile_rule(fe, cfg)
    for valid in tc.valid {
      let hits = match_count(fe, rule, valid)
      if hits != 0 {
        abort(
          "rule " +
          tc.rule_id +
          " unexpectedly matched valid case: " +
          valid +
          " (hits=" +
          hits.to_string() +
          ")",
        )
      }
    }
    for invalid in tc.invalid {
      let hits = match_count(fe, rule, invalid.input)
      if hits == 0 {
        abort("rule " + tc.rule_id + " missed invalid case: " + invalid.input)
      }
      let output = rewrite_source(fe, rule, invalid.input)
      match invalid.output {
        Some(expected) =>
          if output != expected {
            abort(
              "rule " +
              tc.rule_id +
              " produced wrong output\n  expected: " +
              expected +
              "\n  actual:   " +
              output,
            )
          }
        None =>
          if output != invalid.input {
            abort(
              "diagnostic rule " +
              tc.rule_id +
              " must not rewrite input, got: " +
              output,
            )
          }
      }
    }
  }
}

///|
test "ruleset registry resolves both canonical and short names" {
  let canonical = @liwensg_rulesets.lookup_builtin_ruleset("builtin:moonbit-1.0")
  let short = @liwensg_rulesets.lookup_builtin_ruleset("moonbit-1.0")
  assert_true(canonical is Some(_))
  assert_true(short is Some(_))
  assert_eq(canonical.unwrap().length(), 17)
  assert_eq(short.unwrap().length(), 17)
  assert_true(@liwensg_rulesets.lookup_builtin_ruleset("unknown") is None)
  assert_eq(
    @liwensg_rulesets.lookup_builtin_ruleset("builtin:starter-polyglot")
    .unwrap()
    .length(),
    4,
  )
}

///|
test "all 16 logical rule ids are present exactly once" {
  let ids : Array[String] = [
    "mbt-array-new-to-ctor",
    "mbt-stringbuilder-new-to-ctor",
    "mbt-not-fn-to-bang",
    "mbt-derive-show-to-debug",
    "mbt-pipeline-fn-to-arrow",
    "mbt-bigint-from-hex",
    "mbt-bigint-to-hex",
    "mbt-sub-to-exact-view",
    "mbt-buffer-logger-removed-audit",
    "mbt-strconv-removed-audit",
    "mbt-no-unwrap-in-lib",
    "mbt-double-negation-simplify",
    "mbt-len-zero-to-is-empty",
    "mbt-map-contains-then-get",
    "mbt-loop-string-concat",
    "mbt-redundant-self-comparison",
  ]
  assert_eq(ids.length(), 16)
  let rules = @liwensg_rulesets.builtin_moonbit_1_0_rules()
  // Rule 03 is the only logical rule split into two configurations.
  assert_eq(rules.length(), 17)
  for id in ids {
    let mut hits = 0
    for cfg in rules {
      let matched = if id == "mbt-not-fn-to-bang" {
        cfg.id == "mbt-not-fn-to-bang-atom" ||
        cfg.id == "mbt-not-fn-to-bang-complex"
      } else {
        cfg.id == id
      }
      if matched {
        hits = hits + 1
      }
    }
    let expected = if id == "mbt-not-fn-to-bang" { 2 } else { 1 }
    assert_eq(hits, expected)
  }
}

///|
test "playground presets and polyglot starter rules are complete" {
  let presets = @liwensg_rulesets.builtin_playground_presets()
  assert_eq(presets.length(), 6)
  assert_true(@liwensg_rulesets.lookup_playground_preset("moonbit-1-0-migration") is Some(_))
  assert_true(@liwensg_rulesets.lookup_playground_preset("pending") is None)
  let starters = @liwensg_rulesets.starter_polyglot_rules()
  assert_eq(starters.length(), 4)
  assert_eq(
    @liwensg_rulesets.starter_rules_for_language(@cst.LangId::MoonBit).length(),
    1,
  )
  assert_eq(
    @liwensg_rulesets.starter_rules_for_language(@cst.LangId::TypeScript).length(),
    1,
  )
  assert_eq(
    @liwensg_rulesets.starter_rules_for_language(@cst.LangId::Python).length(),
    1,
  )
  assert_eq(
    @liwensg_rulesets.starter_rules_for_language(@cst.LangId::Rust).length(),
    1,
  )
  // The MoonBit starter rule must itself compile.
  let fe = test_frontend()
  for cfg in @liwensg_rulesets.starter_rules_for_language(@cst.LangId::MoonBit) {
    let _ = compile_rule(fe, cfg)
  }
}
