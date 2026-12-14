name = "zhanshishan/liwensg_yaml"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

keywords = [ "ast-grep", "codemod", "yaml", "rule" ]

description = "YAML front-end for the LIWENSG RuleConfig schema."

preferred_target = "wasm"

supported_targets = "+native+wasm+js+wasm-gc+llvm"

import {
  "bobzhang/yaml@0.1.3",
  "zhanshishan/liwensg_core@0.1.0",
}
