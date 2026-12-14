name = "zhanshishan/liwensg_wasm"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

keywords = [ "wasm", "playground", "codemod", "ast-grep" ]

preferred_target = "js"

supported_targets = "+js+wasm-gc"

description = "Flat JSON ABI for the zero-install LIWENSG browser Playground (js + wasm-gc)."

import {
  "zhanshishan/liwensg_core@0.1.0",
  "zhanshishan/liwensg_yaml@0.1.0",
  "zhanshishan/liwensg_moonbit@0.1.0",
  "zhanshishan/liwensg_treesitter@0.1.0",
  "zhanshishan/liwensg_rulesets@0.1.0",
}
