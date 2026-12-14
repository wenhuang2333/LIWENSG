name = "zhanshishan/liwensg_rulesets"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

keywords = [ "moonbit", "codemod", "ruleset", "migration", "ast-grep" ]

preferred_target = "wasm"

supported_targets = "+native+wasm+js+wasm-gc"

description = "Zero-dependency built-in LIWENSG rulesets: the 16 zero-collision MoonBit 1.0 rules and polyglot playground starters."

import {
  "zhanshishan/liwensg_core@0.1.0",
  "zhanshishan/liwensg_moonbit@0.1.0",
}
