# liwensg_rulesets

Zero-dependency built-in rulesets for LIWENSG.

- `builtin:moonbit-1.0` — the 16 zero-collision MoonBit 1.0 migration and
  safety rules from the design specification, including the flagship
  `mbt-sub-to-exact-view` Tier 2 demonstration rule.
- `builtin:starter-polyglot` — small starter rules for MoonBit, TypeScript,
  Python and Rust plus the six browser Playground preset descriptors.

```moonbit nocheck
///|
let rules = @liwensg_rulesets.builtin_moonbit_1_0_rules()

///|
let presets = @liwensg_rulesets.builtin_playground_presets()
```
