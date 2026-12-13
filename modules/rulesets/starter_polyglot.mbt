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
/// Metadata for one zero-install browser Playground preset.
pub(all) struct PlaygroundPreset {
  id : String
  title : String
  badge : String
  lang : @cst.LangId
  source : String
  rule_or_pattern : String
  rewrite : String?
  fixpoint : Bool
}

///|
/// A minimal starter rule for one of the four polyglot playground languages.
fn starter_config(
  id : String,
  lang : @cst.LangId,
  rule : @rule.RuleNode,
  fix : String?,
  severity : @rule.Severity,
  message : String,
) -> @rule.RuleConfig {
  {
    id,
    language: lang,
    severity,
    message,
    note: None,
    url: None,
    files: Array(),
    ignores: Array(),
    utils: Map([]),
    rule,
    constraints: Map([]),
    transform: Map([]),
    fix,
    fixpoint: None,
  }
}

///|
/// Starter rules covering MoonBit, TypeScript, Python and Rust. These are
/// intentionally small, composable examples used by the Playground and by
/// `liwensg scan` before a project-specific ruleset is supplied.
pub fn starter_polyglot_rules() -> Array[@rule.RuleConfig] {
  [
    starter_config(
      "starter-moonbit-array-ctor",
      @cst.LangId::MoonBit,
      @rule.RuleNode::pattern("Array::new($$$ARGS)"),
      Some("Array($$$ARGS)"),
      @rule.Severity::Warning,
      "Prefer the Array(...) constructor over the deprecated Array::new(...)",
    ),
    starter_config(
      "starter-typescript-console-log",
      @cst.LangId::TypeScript,
      @rule.RuleNode::pattern("console.log($$$ARGS)"),
      Some("console.debug($$$ARGS)"),
      @rule.Severity::Info,
      "Route console.log through console.debug for consistent log levels",
    ),
    starter_config(
      "starter-python-print",
      @cst.LangId::Python,
      @rule.RuleNode::pattern("print($$$ARGS)"),
      Some("builtins.print($$$ARGS)"),
      @rule.Severity::Info,
      "Qualify print with builtins for explicit module provenance",
    ),
    starter_config(
      "starter-rust-unwrap",
      @cst.LangId::Rust,
      @rule.RuleNode::pattern("$EXPR.unwrap()"),
      None,
      @rule.Severity::Warning,
      "Avoid unwrap() in library code; propagate or handle the error",
    ),
  ]
}

///|
/// The six "one-click demo" presets from the Playground design (doc 06 §4.3).
pub fn builtin_playground_presets() -> Array[PlaygroundPreset] {
  [
    {
      id: "moonbit-1-0-migration",
      title: "MoonBit 1.0 一键破坏性迁移",
      badge: "0-Collision Ruleset",
      lang: @cst.LangId::MoonBit,
      source:
        "#derive(Eq, Show)\nstruct User { name : String }\n\nfn main {\n  let xs = Array::new(capacity=4)\n  let ok = not(xs.length() == 0)\n  let s = xs |> fn(v) { v }\n}\n",
      rule_or_pattern: "builtin:moonbit-1.0",
      rewrite: None,
      fixpoint: true,
    },
    {
      id: "interval-forest",
      title: "5 层嵌套 + 无括号左结合一步收敛",
      badge: "Interval Forest",
      lang: @cst.LangId::MoonBit,
      source: "fn f(a, b, c, d) { ((((a + b) + c) + d)) }\n",
      rule_or_pattern: "$X + $Y",
      rewrite: Some("add($X, $Y)"),
      fixpoint: false,
    },
    {
      id: "tier1-bisect",
      title: "Tier 1 语法守恒二分自愈可视化",
      badge: "Delta-Debugging",
      lang: @cst.LangId::MoonBit,
      source:
        "fn f(a) {\n  legacy(a)\n  legacy(a)\n  legacy(a)\n  legacy(a)\n}\n",
      rule_or_pattern: "legacy($X)",
      rewrite: Some("modern($X)"),
      fixpoint: true,
    },
    {
      id: "incremental-fixpoint",
      title: "Tree-sitter 增量定点 vs 全量对比",
      badge: "Incremental Fixpoint",
      lang: @cst.LangId::TypeScript,
      source:
        "function total(a: number, b: number, c: number) {\n  return a + b + c;\n}\n",
      rule_or_pattern: "$A + $B",
      rewrite: Some("add($A, $B)"),
      fixpoint: true,
    },
    {
      id: "bounded-safety",
      title: "振荡环检测 & 膨胀炸弹熔断",
      badge: "Bounded Safety",
      lang: @cst.LangId::MoonBit,
      source: "fn f(a, b) { a + b }\n",
      rule_or_pattern: "$A + $B",
      rewrite: Some("$B + $A"),
      fixpoint: true,
    },
    {
      id: "polyglot-memo-trail",
      title: "多语言变长回溯与空列表清理",
      badge: "Polyglot Memo-Trail",
      lang: @cst.LangId::Python,
      source:
        "def demo():\n    call(\n        first,\n        0,\n        second,\n        third,\n    )\n",
      rule_or_pattern: "call($$$PRE, 0, $$$POST)",
      rewrite: Some("invoke($$$PRE, 0, $$$POST)"),
      fixpoint: false,
    },
  ]
}

///|
/// Look up one Playground preset by its stable id.
pub fn lookup_playground_preset(id : String) -> PlaygroundPreset? {
  for preset in builtin_playground_presets() {
    if preset.id == id {
      return Some(preset)
    }
  }
  None
}

///|
/// Starter rules filtered to one language.
pub fn starter_rules_for_language(lang : @cst.LangId) -> Array[@rule.RuleConfig] {
  let out : Array[@rule.RuleConfig] = Array()
  for config in starter_polyglot_rules() {
    if config.language == lang {
      out.push(config)
    }
  }
  out
}
