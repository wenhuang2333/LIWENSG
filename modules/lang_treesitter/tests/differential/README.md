# Differential Test Catalogue — 25 curated `ast-grep` cases

The executable cases live in [`differential_25_test.mbt`](../differential_25_test.mbt)
and run with:

```bash
moon -C modules/lang_treesitter test --target native
```

All expectations are byte/node exact against the documented `ast-grep`
semantics: relation operators scan the CST with `Neighbor` (immediate
parent/child/adjacent sibling), `End` (unbounded ancestor/descendant/sibling
scan) and `Until` (stop before crossing a boundary node). Field filters select
the relation edge (for `inside`) or the direct child branch (for `has`) or the
sibling (for `follows` / `precedes`).

| ID | Language | Operator / feature | Source shape | Expected |
| --- | --- | --- | --- | --- |
| DIF-01 | TypeScript | `inside` × `Neighbor` × `field` | `const y = foo(1, 2)` | `field=value` → 2, `field=name` → 0 |
| DIF-02 | TypeScript | `inside` × `End` vs `Neighbor` | `a + b` inside `function` | `End` → 1, `Neighbor` → 0 |
| DIF-03 | TypeScript | `inside` × `Until(function_declaration)` | 1 nested + 2 top-level calls | boundary hides nested → 2 |
| DIF-04 | TypeScript | `has` × `Neighbor` × `field` | `foo(1, 2)` call | `field=arguments` → 2, `field=function` → 0 |
| DIF-05 | TypeScript | `has` × `End` | `a + b` deeply inside one of two functions | 1 |
| DIF-06 | TypeScript | `follows` × `Neighbor` | `const x …; return x` | return follows declaration → 1 |
| DIF-07 | TypeScript | `precedes` × `Neighbor` | declaration then `return` | declaration precedes return → 1 |
| DIF-08 | TypeScript | `follows` × `End` | 2 declarations, 1 return | only the second declaration has an earlier sibling → 1 |
| DIF-09 | TypeScript | `precedes` × `End` | 2 declarations, 1 return | both declarations have a later return → 2 |
| DIF-10 | Python | `inside` × `End` | 1 nested + 2 top-level calls | nested call → 1 |
| DIF-11 | Python | `has` × `Neighbor` × `field` | 2 calls with argument lists | 2 |
| DIF-12 | Rust | `follows` / `precedes` × `Neighbor` | two `let` bindings | 1 / 1 |
| DIF-13 | TypeScript | `all` with a leading `not` | `foo` and `bar` calls | `not bar` reordered before positive pattern → 1 |
| DIF-14 | TypeScript | `not` scope isolation | `foo(1, 2)` | `$Y` bound inside `not` never leaks → 1, `Y = None` |
| DIF-15 | TypeScript | multi-candidate `has` backtracking + `constraints` | `foo(1, 2)` / `foo(5, 6)` | literals in 6..9 → 1; constrained `$A:number` → 2 |
| DIF-16 | TypeScript | `utils` + `matches` | numeric vs string call args | 1 |
| DIF-17 | TypeScript | 5-level `strictness` | `foo(1)`, `foo(/* note */ 1)`, `foo(2)` | Cst 1, Smart 2, Ast 2, Relaxed 2, Signature 3 |
| DIF-18 | TypeScript | `all` + `any` + `not` + `inside` | calls inside / outside a function | only `foo(1)` inside the function → 1 |
| DIF-19 | TypeScript | variadic argument reordering | `foo(1, 2, 3)` | `foo(2, 3, 1)` |
| DIF-20 | Python | variadic argument reordering | `foo(1, 2, 3)` | `foo(2, 3, 1)` |
| DIF-21 | Rust | variadic argument reordering | `foo(1, 2, 3)` | `foo(2, 3, 1)` |
| DIF-22 | TypeScript | empty-list delimiter cleanup | `f()` → `g($$$ARGS, 0)` | `g(0)` (no orphan comma) |
| DIF-23 | TypeScript | multi-line indentation preservation | `  return foo(1, 2);` | `  return bar(1, 2);` |
| DIF-24 | TypeScript | nested single-pass expression rewrite | `a + b + c + d` | `add(add(add(a, b), c), d)` in 1 iteration |
| DIF-25 | TypeScript | incremental vs full fixpoint | 500+ line file, 2-rule cascade | byte-identical output, identical iteration count |

## Reproduction

```bash
export PATH="$HOME/.moon/bin:$PATH"
moon -C modules/lang_treesitter test --target native -p zhanshishan/liwensg_treesitter/tests
```

Each case compiles rules through the real `@engine.Engine` facade and asserts
either the exact node count, the sorted matched-text set, or the exact rewritten
bytes, so a semantic regression fails with a diff rather than a vague count.
