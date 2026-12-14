name = "zhanshishan/liwensg_treesitter"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

preferred_target = "wasm-gc"

supported_targets = "+native+js+wasm-gc"

keywords = [ "tree-sitter", "cst", "frontend", "typescript", "rust" ]

description = "Tree-sitter frontend adapter for LIWENSG."

import {
  "zhanshishan/liwensg_core@0.1.0",
  "moonbit-community/treesitter@0.1.1",
}
