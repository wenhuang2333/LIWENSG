name = "zhanshishan/liwensg_mcp"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/wenhuang2333/LIWENSG"

license = "Apache-2.0"

keywords = [ "mcp", "json-rpc", "codemod", "ast-grep", "agent" ]

preferred_target = "native"

supported_targets = "+native+llvm"

description = "Transport-decoupled LIWENSG MCP server: five transactional tools over JSON-RPC 2.0 stdio."

import {
  "zhanshishan/liwensg_core@0.1.0",
  "zhanshishan/liwensg_yaml@0.1.0",
  "zhanshishan/liwensg_moonbit@0.1.0",
  "zhanshishan/liwensg_treesitter@0.1.0",
  "zhanshishan/liwensg_rulesets@0.1.0",
  "zhanshishan/liwensg_native@0.1.0",
}
