name = "zhanshishan/liwensg_moonbit"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

preferred_target = "wasm"

supported_targets = "+native+wasm+js+wasm-gc"

keywords = [ "moonbit", "cst", "frontend", "codemod", "static-analysis" ]

description = "MoonBit untyped_cst frontend adapter for LIWENSG."

import {
  "zhanshishan/liwensg_core@0.1.0",
  "moonbitlang/parser@0.4.10",
}
