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
/// One embedded self-test case for a built-in rule.
///
/// `output` is `None` for diagnostic-only rules: those rules report matches
/// but never rewrite the source.
pub(all) struct RuleCase {
  input : String
  output : String?
}

///|
/// The valid / invalid fixtures attached to one built-in rule.
pub(all) struct RuleTestCase {
  rule_id : String
  valid : Array[String]
  invalid : Array[RuleCase]
}

// ---------------------------------------------------------------------------
// Construction helpers
// ---------------------------------------------------------------------------

///|
fn ptn(code : String) -> @rule.RuleNode {
  @rule.RuleNode::pattern(code)
}

///|
fn kind(name : String) -> @rule.RuleNode {
  @rule.RuleNode::kind(name)
}

///|
fn any_of(nodes : Array[@rule.RuleNode]) -> @rule.RuleNode {
  @rule.RuleNode::any(nodes)
}

///|
fn all_of(nodes : Array[@rule.RuleNode]) -> @rule.RuleNode {
  @rule.RuleNode::all(nodes)
}

///|
fn has_child(node : @rule.RuleNode, stop_by~ : @rule.StopBy) -> @rule.RuleNode {
  @rule.RuleNode::has(node, stop_by~)
}

///|
fn inside(node : @rule.RuleNode, stop_by~ : @rule.StopBy) -> @rule.RuleNode {
  @rule.RuleNode::inside(node, stop_by~)
}

///|
fn not_node(node : @rule.RuleNode) -> @rule.RuleNode {
  @rule.RuleNode::not(node)
}

///|
fn rule_config(
  id : String,
  rule : @rule.RuleNode,
  fix : String?,
  severity : @rule.Severity,
  message : String,
  note : String?,
  files : Array[String],
  ignores : Array[String],
  constraints : Map[String, @rule.RuleNode],
  fixpoint : @rule.FixpointPolicy?,
) -> @rule.RuleConfig {
  {
    id,
    language: @cst.LangId::MoonBit,
    severity,
    message,
    note,
    url: None,
    files,
    ignores,
    utils: Map([]),
    rule,
    constraints,
    transform: Map([]),
    fix,
    fixpoint,
  }
}

///|
fn empty_constraints() -> Map[String, @rule.RuleNode] {
  Map([])
}

///|
fn no_strings() -> Array[String] {
  Array()
}

///|
fn fixpoint_policy(
  enabled : Bool,
  max_iterations : Int32,
  enforce_syntax_guard : Bool,
) -> @rule.FixpointPolicy {
  {
    enabled: Some(enabled),
    max_iterations: Some(max_iterations),
    max_growth_ratio: None,
    enforce_syntax_guard: Some(enforce_syntax_guard),
    enable_incremental: None,
  }
}

// ---------------------------------------------------------------------------
// Rule 03 shared constraints
// ---------------------------------------------------------------------------

///|
/// Atomic expression shapes that never need parentheses when negated.
fn not_atom_constraint() -> @rule.RuleNode {
  any_of([
    has_child(kind("identifier"), stop_by=@rule.StopBy::Neighbor),
    has_child(kind("call_expr"), stop_by=@rule.StopBy::Neighbor),
    has_child(kind("dot_call_expr"), stop_by=@rule.StopBy::Neighbor),
    has_child(kind("field_expr"), stop_by=@rule.StopBy::Neighbor),
    has_child(kind("group_expr"), stop_by=@rule.StopBy::Neighbor),
  ])
}

// ---------------------------------------------------------------------------
// Rules 01 ~ 16 (Rule 03 is split into two mutually exclusive sub-rules)
// ---------------------------------------------------------------------------

///|
/// Rule 01: `Array::new(...)` -> `Array(...)`.
pub fn rule_mbt_array_new_to_ctor() -> @rule.RuleConfig {
  rule_config(
    "mbt-array-new-to-ctor",
    ptn("Array::new($$$ARGS)"),
    Some("Array($$$ARGS)"),
    @rule.Severity::Warning,
    "MoonBit 1.0 中 Array::new(...) 已废弃，请迁移为构造函数 Array(...)",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 02: `StringBuilder::new(...)` -> `StringBuilder(...)`.
pub fn rule_mbt_stringbuilder_new_to_ctor() -> @rule.RuleConfig {
  rule_config(
    "mbt-stringbuilder-new-to-ctor",
    ptn("StringBuilder::new($$$ARGS)"),
    Some("StringBuilder($$$ARGS)"),
    @rule.Severity::Warning,
    "MoonBit 1.0 中 StringBuilder::new(...) 已废弃，请迁移为构造函数 StringBuilder(...)",
    Some(
      "注意：MoonBit 1.0 中 StringBuilder(size_hint=...) 的容量单位已统一为 UTF-16 码元。",
    ),
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 03a: atomic `not($X)` -> `!$X`.
pub fn rule_mbt_not_fn_to_bang_atom() -> @rule.RuleConfig {
  let constraints : Map[String, @rule.RuleNode] = Map([])
  constraints.set("X", not_atom_constraint())
  rule_config(
    "mbt-not-fn-to-bang-atom",
    ptn("not($X)"),
    Some("!$X"),
    @rule.Severity::Warning,
    "MoonBit 1.0 中 `not($X)` 已废弃，请使用 `!$X`",
    None,
    no_strings(),
    no_strings(),
    constraints,
    None,
  )
}

///|
/// Rule 03b: composite `not($X)` -> `!($X)` so operator precedence is kept.
pub fn rule_mbt_not_fn_to_bang_complex() -> @rule.RuleConfig {
  let constraints : Map[String, @rule.RuleNode] = Map([])
  constraints.set("X", not_node(not_atom_constraint()))
  rule_config(
    "mbt-not-fn-to-bang-complex",
    ptn("not($X)"),
    Some("!($X)"),
    @rule.Severity::Warning,
    "MoonBit 1.0 中 `not($X)` 已废弃，请使用 `!($X)`",
    None,
    no_strings(),
    no_strings(),
    constraints,
    None,
  )
}

///|
/// Rule 03 (both halves).
pub fn rule_mbt_not_fn_to_bang() -> Array[@rule.RuleConfig] {
  [rule_mbt_not_fn_to_bang_atom(), rule_mbt_not_fn_to_bang_complex()]
}

///|
/// Rule 04: `#derive(..., Show, ...)` -> `#derive(..., @debug.Debug, ...)`.
pub fn rule_mbt_derive_show_to_debug() -> @rule.RuleConfig {
  rule_config(
    "mbt-derive-show-to-debug",
    ptn("#derive($$$PRE, Show, $$$POST)"),
    Some("#derive($$$PRE, @debug.Debug, $$$POST)"),
    @rule.Severity::Warning,
    "MoonBit 1.0 中 `#derive(Show)` 已废弃，请迁移为 `#derive(@debug.Debug)` 或手工实现 `Show`",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 05: `|> fn($PARAM) { ... }` -> `|> $PARAM => { ... }`.
pub fn rule_mbt_pipeline_fn_to_arrow() -> @rule.RuleConfig {
  let constraints : Map[String, @rule.RuleNode] = Map([])
  constraints.set("PARAM", kind("param_positional_untyped"))
  rule_config(
    "mbt-pipeline-fn-to-arrow",
    ptn("$EXPR |> fn($PARAM) { $$$BODY }"),
    Some("$EXPR |> $PARAM => { $$$BODY }"),
    @rule.Severity::Warning,
    "管道右侧匿名函数 `|> fn($PARAM) { ... }` 在 1.0 已废弃，请使用箭头语法 `|> $PARAM => { ... }`",
    None,
    no_strings(),
    no_strings(),
    constraints,
    None,
  )
}

///|
/// Rule 06: `BigInt::from_hex($S)` -> `BigInt::from_string($S, radix=16)`.
pub fn rule_mbt_bigint_from_hex() -> @rule.RuleConfig {
  rule_config(
    "mbt-bigint-from-hex",
    ptn("BigInt::from_hex($S)"),
    Some("BigInt::from_string($S, radix=16)"),
    @rule.Severity::Error,
    "BigInt::from_hex 在 MoonBit 1.0 已移除，请迁移为 BigInt::from_string($S, radix=16)",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 07: `BigInt::to_hex($X)` / `$X.to_hex()` -> `$X.to_string(radix=16)`.
pub fn rule_mbt_bigint_to_hex() -> @rule.RuleConfig {
  rule_config(
    "mbt-bigint-to-hex",
    any_of([ptn("BigInt::to_hex($X)"), ptn("$X.to_hex()")]),
    Some("$X.to_string(radix=16)"),
    @rule.Severity::Error,
    "BigInt::to_hex 在 MoonBit 1.0 已移除，请迁移为 to_string(radix=16)",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 08: the flagship `.sub(...)` -> `.exact_view(...)` migration.
pub fn rule_mbt_sub_to_exact_view() -> @rule.RuleConfig {
  rule_config(
    "mbt-sub-to-exact-view",
    ptn("$RECV.sub($$$ARGS)"),
    Some("$RECV.exact_view($$$ARGS)"),
    @rule.Severity::Warning,
    "容器切片 `.sub(...)` 在 MoonBit 1.0 已废弃，请迁移为严格边界 `.exact_view(...)`（建议开启 --type-guard 自动保护 Int::sub 等数值减法）",
    Some(
      "纯 Wasm 环境可加 `has: { kind: labelled_arg, stopBy: end }` 收紧为仅匹配带 start=/end= 命名参数的切片调用。",
    ),
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 09: audit `@buffer.Buffer` Logger-style writes.
pub fn rule_mbt_buffer_logger_removed_audit() -> @rule.RuleConfig {
  let writes = any_of([
    ptn("$BUF.write_string($S)"),
    ptn("$BUF.write_substring($S, $$$REST)"),
    ptn("$BUF.write_char($C)"),
  ])
  let buffer_origin = any_of([
    ptn("@buffer.new($$$_)"),
    ptn("@buffer.Buffer($$$_)"),
  ])
  let block_with_buffer = all_of([
    kind("block_expr"),
    has_child(buffer_origin, stop_by=@rule.StopBy::End),
  ])
  rule_config(
    "mbt-buffer-logger-removed-audit",
    all_of([writes, inside(block_with_buffer, stop_by=@rule.StopBy::End)]),
    None,
    @rule.Severity::Error,
    "MoonBit 1.0 已移除 @buffer.Buffer 的 Logger 文本写入实现，请迁移至 StringBuilder 或显式 UTF-8 编码写入",
    Some(
      "对于纯文本拼接请改用 StringBuilder()；若需写入 UTF-8 字节请使用 @utf8.encode 后调用 write_bytes。",
    ),
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 10: audit removed `@strconv.*` calls.
pub fn rule_mbt_strconv_removed_audit() -> @rule.RuleConfig {
  rule_config(
    "mbt-strconv-removed-audit",
    any_of([
      ptn("@strconv.parse_int($$$_)"),
      ptn("@strconv.parse_int64($$$_)"),
      ptn("@strconv.parse_uint($$$_)"),
      ptn("@strconv.parse_double($$$_)"),
      ptn("@strconv.parse_bool($$$_)"),
    ]),
    None,
    @rule.Severity::Error,
    "MoonBit 1.0 已移除 @strconv 包，请迁移至 @string.parse_int / @string.parse_double / @string.parse_bool",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 11: `.unwrap()` outside tests is a library safety hazard.
pub fn rule_mbt_no_unwrap_in_lib() -> @rule.RuleConfig {
  rule_config(
    "mbt-no-unwrap-in-lib",
    all_of([
      ptn("$EXPR.unwrap()"),
      not_node(inside(kind("test_decl"), stop_by=@rule.StopBy::End)),
    ]),
    None,
    @rule.Severity::Warning,
    "非测试库代码应避免直接调用 .unwrap()，建议使用模式匹配、guard 或 suberror 错误传播",
    None,
    no_strings(),
    ["**/*_test.mbt", "**/*_wbtest.mbt"],
    empty_constraints(),
    None,
  )
}

///|
/// Rule 12: simplify redundant double negation to a fixpoint.
pub fn rule_mbt_double_negation_simplify() -> @rule.RuleConfig {
  rule_config(
    "mbt-double-negation-simplify",
    any_of([ptn("!!$X"), ptn("not(not($X))")]),
    Some("$X"),
    @rule.Severity::Info,
    "消除冗余双重逻辑否定 `!!$X` / `not(not($X))`",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    Some(fixpoint_policy(true, 8, true)),
  )
}

///|
/// Rule 13: `.length() == 0` -> `.is_empty()`.
pub fn rule_mbt_len_zero_to_is_empty() -> @rule.RuleConfig {
  rule_config(
    "mbt-len-zero-to-is-empty",
    any_of([ptn("$XS.length() == 0"), ptn("0 == $XS.length()")]),
    Some("$XS.is_empty()"),
    @rule.Severity::Info,
    "使用 `.is_empty()` 替代 `.length() == 0` 语义更清晰且对惰性容器更友好",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 14: `contains` followed by `get` / indexing does a redundant hash.
pub fn rule_mbt_map_contains_then_get() -> @rule.RuleConfig {
  let body = ptn("$M.get($K)")
  rule_config(
    "mbt-map-contains-then-get",
    all_of([
      ptn("if $M.contains($K) { $$$BODY }"),
      has_child(body, stop_by=@rule.StopBy::End),
    ]),
    None,
    @rule.Severity::Warning,
    "检测到对 $M[$K] 先 contains 再 get/下标查表，建议改用 `match $M.get($K)` 消除二次哈希开销",
    None,
    no_strings(),
    no_strings(),
    empty_constraints(),
    None,
  )
}

///|
/// Rule 15: quadratic string concatenation inside a loop.
pub fn rule_mbt_loop_string_concat() -> @rule.RuleConfig {
  let part = any_of([
    kind("string_literal"),
    kind("interp_expr"),
    has_child(kind("string_literal"), stop_by=@rule.StopBy::End),
  ])
  let constraints : Map[String, @rule.RuleNode] = Map([])
  constraints.set("PART", part)
  let loop_context = any_of([
    kind("for_expr"),
    kind("for_each_expr"),
    kind("while_expr"),
  ])
  rule_config(
    "mbt-loop-string-concat",
    all_of([
      any_of([ptn("$S + $PART"), ptn("$S += $PART")]),
      inside(loop_context, stop_by=@rule.StopBy::End),
    ]),
    None,
    @rule.Severity::Warning,
    "循环内反复字符串拼接存在 O(n^2) 内存分配，建议使用 StringBuilder()",
    None,
    no_strings(),
    no_strings(),
    constraints,
    None,
  )
}

///|
/// Rule 16: `$X == $X` / `$X != $X` copy-paste defect detector.
pub fn rule_mbt_redundant_self_comparison() -> @rule.RuleConfig {
  let constraints : Map[String, @rule.RuleNode] = Map([])
  constraints.set(
    "X",
    not_node(any_of([kind("constant_expr"), kind("string_literal")])),
  )
  rule_config(
    "mbt-redundant-self-comparison",
    any_of([ptn("$X == $X"), ptn("$X != $X")]),
    None,
    @rule.Severity::Error,
    "检测到自比较 `$X == $X` 或 `$X != $X`，通常是拷贝粘贴缺陷（若为 NaN 检测请使用 `.is_nan()`）",
    None,
    no_strings(),
    no_strings(),
    constraints,
    None,
  )
}

// ---------------------------------------------------------------------------
// Ruleset registry
// ---------------------------------------------------------------------------

///|
/// The canonical human-readable ruleset name.
pub const BUILTIN_MOONBIT_1_0 : String = "builtin:moonbit-1.0"

///|
/// All built-in MoonBit 1.0 rules, in rule number order. Rule 03 contributes
/// two mutually exclusive configurations, so the array holds 17 entries.
pub fn builtin_moonbit_1_0_rules() -> Array[@rule.RuleConfig] {
  [
    rule_mbt_array_new_to_ctor(),
    rule_mbt_stringbuilder_new_to_ctor(),
    rule_mbt_not_fn_to_bang_atom(),
    rule_mbt_not_fn_to_bang_complex(),
    rule_mbt_derive_show_to_debug(),
    rule_mbt_pipeline_fn_to_arrow(),
    rule_mbt_bigint_from_hex(),
    rule_mbt_bigint_to_hex(),
    rule_mbt_sub_to_exact_view(),
    rule_mbt_buffer_logger_removed_audit(),
    rule_mbt_strconv_removed_audit(),
    rule_mbt_no_unwrap_in_lib(),
    rule_mbt_double_negation_simplify(),
    rule_mbt_len_zero_to_is_empty(),
    rule_mbt_map_contains_then_get(),
    rule_mbt_loop_string_concat(),
    rule_mbt_redundant_self_comparison(),
  ]
}

///|
/// Look up a built-in ruleset by name. Both `builtin:moonbit-1.0` and the
/// short alias `moonbit-1.0` resolve to the 16-rule MoonBit 1.0 package.
pub fn lookup_builtin_ruleset(name : String) -> Array[@rule.RuleConfig]? {
  match name {
    "builtin:moonbit-1.0" | "moonbit-1.0" | "builtin:moonbit-1.0-rc1" =>
      Some(builtin_moonbit_1_0_rules())
    "builtin:starter-polyglot" | "starter-polyglot" =>
      Some(starter_polyglot_rules())
    _ => None
  }
}

// ---------------------------------------------------------------------------
// Embedded self-test fixtures
// ---------------------------------------------------------------------------

///|
fn case(input : String, output : String) -> RuleCase {
  { input, output: Some(output) }
}

///|
fn diag_case(input : String) -> RuleCase {
  { input, output: None }
}

///|
/// Complete `valid` / `invalid` fixtures for every built-in MoonBit 1.0 rule.
/// `valid` sources must produce zero matches; every `invalid` case must match
/// and, when a fix is present, reproduce `output` byte-for-byte.
pub fn builtin_moonbit_1_0_test_cases() -> Array[RuleTestCase] {
  [
    {
      rule_id: "mbt-array-new-to-ctor",
      valid: [
        "fn f() { let xs = Array(capacity=8) }\n",
        "fn f() { let s = \"Array::new()\" }\n",
        "fn f() { let a = MyArray::new() }\n",
      ],
      invalid: [
        case(
          "fn f() { let xs = Array::new() }\n",
          "fn f() { let xs = Array() }\n",
        ),
        case(
          "fn f() { let xs = Array::new(capacity=64) }\n",
          "fn f() { let xs = Array(capacity=64) }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-stringbuilder-new-to-ctor",
      valid: [
        "fn f() { let s = StringBuilder(size_hint=8) }\n",
        "fn f() { let b = CustomStringBuilder::new() }\n",
        "fn f() { let s = \"StringBuilder::new()\" }\n",
      ],
      invalid: [
        case(
          "fn f() { let s = StringBuilder::new() }\n",
          "fn f() { let s = StringBuilder() }\n",
        ),
        case(
          "fn f() { let s = StringBuilder::new(size_hint=128) }\n",
          "fn f() { let s = StringBuilder(size_hint=128) }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-not-fn-to-bang-atom",
      valid: [
        "fn f(a, b) { let x = not(a == b) }\n",
        "fn f(obj) { let x = obj.not(a) }\n",
        "fn f() { let s = \"not(x)\" }\n",
      ],
      invalid: [
        case(
          "fn f(ready) { let x = not(ready) }\n",
          "fn f(ready) { let x = !ready }\n",
        ),
        case(
          "fn f(xs) { let x = not(xs.is_empty()) }\n",
          "fn f(xs) { let x = !xs.is_empty() }\n",
        ),
        case(
          "fn f(a) { let x = not(f(a)) }\n",
          "fn f(a) { let x = !f(a) }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-not-fn-to-bang-complex",
      valid: [
        "fn f(ready) { let x = not(ready) }\n",
        "fn f(a) { let x = not(f(a)) }\n",
        "fn f() { let s = \"not(a == b)\" }\n",
      ],
      invalid: [
        case(
          "fn f(a, b) { let x = not(a == b) }\n",
          "fn f(a, b) { let x = !(a == b) }\n",
        ),
        case(
          "fn f(a, b) { let x = not(a && b) }\n",
          "fn f(a, b) { let x = !(a && b) }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-derive-show-to-debug",
      valid: [
        "#derive(Eq, @debug.Debug)\nstruct A { x : Int }\n",
        "fn f() { let s = \"#derive(Show)\" }\n",
        "#derive(ShowEq)\nstruct A { x : Int }\n",
      ],
      invalid: [
        case(
          "#derive(Show)\nstruct A { x : Int }\n",
          "#derive(@debug.Debug)\nstruct A { x : Int }\n",
        ),
        case(
          "#derive(Eq, Show, Hash)\nstruct B { y : String }\n",
          "#derive(Eq, @debug.Debug, Hash)\nstruct B { y : String }\n",
        ),
        case(
          "#derive(Eq, Show)\nstruct C { z : Bool }\n",
          "#derive(Eq, @debug.Debug)\nstruct C { z : Bool }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-pipeline-fn-to-arrow",
      valid: [
        "fn f(x) { let y = x |> fn(v : Int) { v + 1 } }\n",
        "fn f(x) { let y = x |> inc }\n",
      ],
      invalid: [
        case(
          "fn f(x) { let y = x |> fn(v) { v + 1 } }\n",
          "fn f(x) { let y = x |> v => { v + 1 } }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-bigint-from-hex",
      valid: [
        "fn f() { let n = BigInt::from_string(\"ff\", radix=16) }\n",
        "fn f() { let s = \"BigInt::from_hex(x)\" }\n",
      ],
      invalid: [
        case(
          "fn f() { let n = BigInt::from_hex(\"deadbeef\") }\n",
          "fn f() { let n = BigInt::from_string(\"deadbeef\", radix=16) }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-bigint-to-hex",
      valid: [
        "fn f(n) { let s = n.to_string(radix=16) }\n",
        "fn f() { let s = \"BigInt::to_hex(n)\" }\n",
      ],
      invalid: [
        case(
          "fn f(n) { let s = BigInt::to_hex(n) }\n",
          "fn f(n) { let s = n.to_string(radix=16) }\n",
        ),
        case(
          "fn f(n) { let s = n.to_hex() }\n",
          "fn f(n) { let s = n.to_string(radix=16) }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-sub-to-exact-view",
      valid: [
        "fn f(a) { let s = a.exact_view(start=1, end=3) }\n",
        "fn f(a) { let s = Array::sub(a, 0) }\n",
        "fn f() { let s = \"a.sub(1)\" }\n",
      ],
      invalid: [
        case(
          "fn f(a) { let s = a.sub(start=1, end=3) }\n",
          "fn f(a) { let s = a.exact_view(start=1, end=3) }\n",
        ),
        case(
          "fn f(a) { let s = a.sub(1) }\n",
          "fn f(a) { let s = a.exact_view(1) }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-buffer-logger-removed-audit",
      valid: [
        "fn f(buf) { buf.write_string(\"no buffer origin\") }\n",
        "fn f() { let b = @buffer.new(); b.write_bytes(b\"x\") }\n",
      ],
      invalid: [
        diag_case("fn f() { let b = @buffer.new(); b.write_string(\"hi\") }\n"),
        diag_case("fn f() { let b = @buffer.new(); b.write_char('x') }\n"),
      ],
    },
    {
      rule_id: "mbt-strconv-removed-audit",
      valid: [
        "fn f() { let x = @string.parse_int(\"12\") }\n",
        "fn f() { let x = @strconvx.parse_int(\"12\") }\n",
      ],
      invalid: [
        diag_case("fn f() { let x = @strconv.parse_int(\"12\") }\n"),
        diag_case("fn f() { let x = @strconv.parse_double(\"1.5\") }\n"),
        diag_case("fn f() { let x = @strconv.parse_bool(\"true\") }\n"),
      ],
    },
    {
      rule_id: "mbt-no-unwrap-in-lib",
      valid: [
        "test \"t\" { let x = maybe.unwrap() }\n",
        "fn f(x) { let y = x.unwrap_or(0) }\n",
      ],
      invalid: [
        diag_case("fn f(x) { let y = x.unwrap() }\n"),
      ],
    },
    {
      rule_id: "mbt-double-negation-simplify",
      valid: [
        "fn f(flag) { let x = flag }\n",
        "fn f(flag) { let x = !flag }\n",
        "fn f(flag) { let x = not(flag) }\n",
      ],
      invalid: [
        case(
          "fn f(flag) { let x = !!flag }\n",
          "fn f(flag) { let x = flag }\n",
        ),
        case(
          "fn f(flag) { let x = not(not(flag)) }\n",
          "fn f(flag) { let x = flag }\n",
        ),
        case(
          "fn f(flag) { let x = !!!!flag }\n",
          "fn f(flag) { let x = flag }\n",
        ),
        case(
          "fn f(flag) { let x = not(not(not(not(flag)))) }\n",
          "fn f(flag) { let x = flag }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-len-zero-to-is-empty",
      valid: [
        "fn f(xs) { let b = xs.is_empty() }\n",
        "fn f(xs) { let b = xs.length() > 0 }\n",
        "fn f(xs) { let b = xs.length() == 1 }\n",
      ],
      invalid: [
        case(
          "fn f(xs) { if xs.length() == 0 { () } }\n",
          "fn f(xs) { if xs.is_empty() { () } }\n",
        ),
        case(
          "fn f(xs) { if 0 == xs.length() { () } }\n",
          "fn f(xs) { if xs.is_empty() { () } }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-map-contains-then-get",
      valid: [
        "fn f(m, k, k2) { if m.contains(k) { use(m.get(k2)) } }\n",
        "fn f(m, k) { if m.get(k) { () } }\n",
      ],
      invalid: [
        diag_case("fn f(m, k) { if m.contains(k) { use(m.get(k)) } }\n"),
        diag_case("fn f(m, k) { if m.contains(k) { let v = m.get(k); use(v) } }\n"),
      ],
    },
    {
      rule_id: "mbt-loop-string-concat",
      valid: [
        "fn f(a, b) { let c = a + b }\n",
        "fn f() { for i in 0..<3 { let x = i + 1 } }\n",
        "fn f() { let s = \"a\" + \"b\" }\n",
      ],
      invalid: [
        diag_case(
          "fn f() { let mut s = \"\"; for i in 0..<3 { s = s + \"x\" } }\n",
        ),
        diag_case(
          "fn f() { let mut s = \"\"; let mut i = 0; while i < 3 { s = s + \"y\"; i = i + 1 } }\n",
        ),
      ],
    },
    {
      rule_id: "mbt-redundant-self-comparison",
      valid: [
        "fn f(a, b) { if a == b { () } }\n",
        "fn f() { if 0 == 0 { () } }\n",
        "fn f() { if \"x\" == \"x\" { () } }\n",
        "fn f(a, b) { if a != b { () } }\n",
      ],
      invalid: [
        diag_case("fn f(a, b) { if a.foo(b) == a.foo(b) { () } }\n"),
        diag_case("fn f(a, b) { if a.foo(b) != a.foo(b) { () } }\n"),
      ],
    },
  ]
}
