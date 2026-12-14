name = "zhanshishan/liwensg_native"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

keywords = [ "moonbit", "native", "transaction", "sandbox", "oracle" ]

preferred_target = "native"

supported_targets = "+native+llvm"

description = "Shared native runtime for LIWENSG: path sandbox, gitignore walker, atomic filesystem transactions, TxStore certificates and the real moon check semantic oracle."

import {
  "moonbitlang/x@0.5.10",
  "zhanshishan/liwensg_core@0.1.0",
  "zhanshishan/liwensg_moonbit@0.1.0",
  "zhanshishan/liwensg_rulesets@0.1.0",
}
