// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

///|
/// Fully parsed command line options. A single struct keeps the five commands
/// uniform and makes the parser trivially unit-testable.
pub(all) struct CliArgs {
  mut command : String
  mut lang : String?
  mut pattern : String?
  mut rewrite : String?
  mut rules : String?
  mut strictness : String
  mut fix : Bool
  mut check : Bool
  mut fixpoint : Bool
  mut max_iter : Int32
  mut incremental : Bool
  mut syntax_guard : Bool
  mut type_guard : Bool
  mut allow_partial : Bool
  mut cert : String?
  mut format : String
  mut no_ignore : Bool
  mut globs : Array[String]
  mut targets : Array[String]
  mut force : Bool
  mut workspace : String?
  mut output : String?
  mut expr : Bool
  mut trivia : Bool
  mut code : String?
  mut file : String?
  mut tx_id : String?
  mut help : Bool
}

///|
/// The five supported subcommands from doc 06 §1.1.
pub fn cli_commands() -> Array[String] {
  ["rewrite", "rollback", "scan", "test", "dump"]
}

///|
fn default_args(command : String) -> CliArgs {
  {
    command,
    lang: None,
    pattern: None,
    rewrite: None,
    rules: None,
    strictness: "smart",
    fix: false,
    check: false,
    fixpoint: false,
    max_iter: 16,
    incremental: true,
    syntax_guard: true,
    type_guard: false,
    allow_partial: false,
    cert: None,
    format: "pretty",
    no_ignore: false,
    globs: Array(),
    targets: Array(),
    force: false,
    workspace: None,
    output: None,
    expr: false,
    trivia: false,
    code: None,
    file: None,
    tx_id: None,
    help: false,
  }
}

///|
fn find_equals(text : String) -> Int {
  let mut i = 0
  while i < text.length() {
    if text.get_char(i).unwrap() == '=' {
      return i
    }
    i = i + 1
  }
  -1
}

///|
fn parse_int_or(text : String, fallback : Int32) -> Int32 {
  let mut value : Int32 = 0
  let mut digits = 0
  for i = 0; i < text.length(); i = i + 1 {
    let c = text.get_char(i).unwrap()
    if c >= '0' && c <= '9' {
      value = value * 10 + (c.to_int() - '0'.to_int())
      digits = digits + 1
    } else {
      return fallback
    }
  }
  if digits == 0 {
    fallback
  } else {
    value
  }
}

///|
fn set_value(
  args : CliArgs,
  key : String,
  value : String,
) -> Result[Unit, String] {
  match key {
    "lang" | "l" => args.lang = Some(value)
    "pattern" | "p" => args.pattern = Some(value)
    "rewrite" | "r" => args.rewrite = Some(value)
    "rules" => args.rules = Some(value)
    "strictness" => args.strictness = value
    "max-iter" => args.max_iter = parse_int_or(value, 16)
    "cert" => args.cert = Some(value)
    "format" => args.format = value
    "glob" => args.globs.push(value)
    "workspace" => args.workspace = Some(value)
    "output" | "o" => args.output = Some(value)
    "file" => args.file = Some(value)
    "code" => args.code = Some(value)
    _ => return Err("unknown option --" + key)
  }
  Ok(())
}

///|
fn set_flag(args : CliArgs, key : String) -> Result[Unit, String] {
  match key {
    "fix" => args.fix = true
    "dry-run" => args.fix = false
    "check" => args.check = true
    "fixpoint" => args.fixpoint = true
    "no-incremental" => args.incremental = false
    "no-syntax-guard" => args.syntax_guard = false
    "type-guard" => args.type_guard = true
    "allow-partial" => args.allow_partial = true
    "no-ignore" => args.no_ignore = true
    "force" => args.force = true
    "expr" => args.expr = true
    "trivia" => args.trivia = true
    "help" | "h" => args.help = true
    _ => return Err("unknown flag --" + key)
  }
  Ok(())
}

///|
/// Parse an argv vector (without the program name). Returns a human-readable
/// message on malformed input; the caller turns that into exit code `2`.
pub fn parse_cli_args(argv : Array[String]) -> Result[CliArgs, String] {
  if argv.is_empty() {
    return Err(
      "missing subcommand (expected one of " + cli_commands().join(", ") + ")",
    )
  }
  if argv[0] == "--help" || argv[0] == "-h" {
    let args = default_args("")
    args.help = true
    return Ok(args)
  }
  let command = argv[0]
  if !cli_commands().contains(command) {
    return Err("unknown subcommand \"" + command + "\"")
  }
  let args = default_args(command)
  let mut i = 1
  let mut positional_only = false
  while i < argv.length() {
    let token = argv[i]
    if positional_only {
      if command == "rollback" {
        match args.tx_id {
          None => args.tx_id = Some(token)
          Some(_) => args.targets.push(token)
        }
      } else if command == "dump" {
        match args.code {
          None => args.code = Some(token)
          Some(_) => args.targets.push(token)
        }
      } else {
        args.targets.push(token)
      }
      i = i + 1
      continue
    }
    if token == "--" {
      positional_only = true
      i = i + 1
      continue
    }
    if token.has_prefix("--") {
      let body = token[2:token.length()].to_owned()
      let eq = find_equals(body)
      if eq >= 0 {
        let key = body[0:eq].to_owned()
        let value = body[eq + 1:body.length()].to_owned()
        match set_value(args, key, value) {
          Ok(_) => ()
          Err(msg) => return Err(msg)
        }
      } else {
        match set_flag(args, body) {
          Ok(_) => ()
          Err(_) =>
            // The flag may still be an option that takes a value.
            if i + 1 >= argv.length() {
              return Err("option --" + body + " requires a value")
            } else {
              let value = argv[i + 1]
              match set_value(args, body, value) {
                Ok(_) => i = i + 1
                Err(msg) => return Err(msg)
              }
            }
        }
      }
    } else if token.has_prefix("-") && token.length() > 1 {
      let body = token[1:token.length()].to_owned()
      let key = body[0:1].to_owned()
      let attached = if body.length() > 1 {
        body[1:body.length()].to_owned()
      } else {
        ""
      }
      if key == "h" {
        args.help = true
      } else {
        let value = if attached != "" {
          if attached.has_prefix("=") {
            attached[1:attached.length()].to_owned()
          } else {
            attached
          }
        } else if i + 1 < argv.length() {
          i = i + 1
          argv[i]
        } else {
          return Err("option -" + key + " requires a value")
        }
        match set_value(args, key, value) {
          Ok(_) => ()
          Err(msg) => return Err(msg)
        }
      }
    } else {
      if command == "rollback" {
        match args.tx_id {
          None => args.tx_id = Some(token)
          Some(_) => args.targets.push(token)
        }
      } else if command == "dump" {
        match args.code {
          None => args.code = Some(token)
          Some(_) => args.targets.push(token)
        }
      } else {
        args.targets.push(token)
      }
    }
    i = i + 1
  }
  Ok(args)
}
