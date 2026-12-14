name = "zhanshishan/liwensg_cli"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

keywords = [ "cli", "codemod", "sarif", "static-analysis", "ast-grep" ]

preferred_target = "native"

supported_targets = "+native+llvm"

description = "Native `liwensg` command line interface: rewrite, rollback, scan, test and dump with OASIS SARIF 2.1.0 output."

import {
  "zhanshishan/liwensg_core@0.1.0",
  "zhanshishan/liwensg_yaml@0.1.0",
  "zhanshishan/liwensg_moonbit@0.1.0",
  "zhanshishan/liwensg_treesitter@0.1.0",
  "zhanshishan/liwensg_rulesets@0.1.0",
  "zhanshishan/liwensg_native@0.1.0",
}
