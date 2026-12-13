# Contributing to LIWENSG

Thank you for helping build the missing safe-rewrite layer of the MoonBit
ecosystem. This document covers the architecture rules, the “add a language in
~48 lines” guide and the pull-request checklist.

## Ground rules

1. **`modules/core` stays dependency-free.** It may import `moonbitlang/core`
   only. Never add a third-party module to `modules/core/moon.pkg`.
2. **Public API is frozen through `.mbti`.** Run `moon info`; CI fails if any
   `pkg.generated.mbti` changes without an intentional API decision.
3. **No warning debt.** Every check and test runs with `--deny-warn`.
4. **Formatting is canonical.** Run `moon fmt` before committing.
5. **Vendored grammars are checksummed.** After touching
   `modules/lang_treesitter/grammars/**`, run
   `python3 scripts/vendor_grammars.py --check`.
6. **Tests first.** New behavior needs a unit test, and matcher/rewriter changes
   should keep the differential and QuickCheck suites green.

## Add a new language in ~48 lines of MoonBit

A frontend implements the `@cst.FrontendAdapter` SPI. Most languages need only
a grammar handle, extension list, lexer spec, context wrappers and a parse
function. The template below (Go shown) is complete:

```moonbit
///|
pub struct GoFrontend {
  lang : @treesitter.Language
}

///|
pub fn GoFrontend::new() -> GoFrontend raise @cst.ParseAdapterError {
  let lang = @ts_bridge.verify_ts_language(@cst.LangId::Custom("go"), @grammar_go.language())
  { lang }
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn lang_id(_self) {
  @cst.LangId::Custom("go")
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn extensions(_self) {
  [".go"]
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn lex_spec(_self) {
  @cst.LexSpec::c_like(raw_backtick_strings=true)
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn context_wrappers(_self) {
  [
    { name: "go_top", prefix: "package __sg__\n", suffix: "", target_kind: None, selector_path: [] },
    {
      name: "go_stmt",
      prefix: "package __sg__\nfunc __sg__() {\n",
      suffix: "\n}",
      target_kind: None,
      selector_path: [ByKind("block"), ByNamedIndex(0)],
    },
  ]
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn is_trivia_kind(_self, kind) {
  kind == "comment"
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn is_unwrap_shell_kind(_self, kind) {
  kind == "expression_statement"
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn parse(self, source) {
  let parser = @treesitter.Parser::new()
  parser.set_language(self.lang) catch {
    e => raise @cst.ParseAdapterError::ParseFailed(lang=@cst.LangId::Custom("go"), detail=Show::to_string(e))
  }
  guard parser.parse(source[:]) is Some(tree) else {
    raise @cst.ParseAdapterError::ParseFailed(lang=@cst.LangId::Custom("go"), detail="no tree")
  }
  @ts_bridge.lower_ts_tree(source, @cst.LangId::Custom("go"), tree, fn(k) { k == "comment" })
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn open_incremental_session(self, source) {
  Some(@ts_bridge.TsIncrementalSession::open(
    self.lang,
    @cst.LangId::Custom("go"),
    source,
    fn(k) { k == "comment" },
  ))
}

///|
pub impl @cst.FrontendAdapter for GoFrontend with fn parse_fragment(_self, _frag, _hint) {
  None
}
```

Steps:

1. Copy the appropriate grammar tables under
   `modules/lang_treesitter/grammars/<lang>/` from the upstream
   `moonbit-community/tree-sitter-*` package and run
   `python3 scripts/vendor_grammars.py --check`.
2. Add the `munit`/`moon.pkg` import and a `lang_<name>` package.
3. Register the frontend in `modules/core/engine` consumers (CLI, MCP,
   `wasm_bridge`) and add the extension → `LangId` mapping.
4. Add CST invariant tests (comments, BOM, CRLF, 4-byte emoji) and one
   differential case under `modules/lang_treesitter/tests/differential_25_test.mbt`.

The shared matcher, rewriter, Tier 1/Tier 2 gates and transaction layer are
language-agnostic and need no changes.

## Pull-request checklist

- [ ] `moon fmt` applied and `moon fmt --check` passes.
- [ ] `moon info` run; `.mbti` diff is intentional.
- [ ] `moon check --deny-warn --target all` for `core`, `rule_yaml`,
      `lang_moonbit`, `rulesets`.
- [ ] `moon test --target native --deny-warn` across the workspace.
- [ ] `modules/core` still has **zero** third-party imports.
- [ ] New behavior covered by a unit test; matcher/rewriter changes keep the
      25 differential cases and 5 QuickCheck properties green.
- [ ] `python3 scripts/vendor_grammars.py --check` passes when grammars change.
- [ ] `moon -C modules/core publish --dry-run` passes.
- [ ] Documentation updated (`README.mbt.md`, `CHANGELOG.md`) and doctests run.
