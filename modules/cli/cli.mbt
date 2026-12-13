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
/// Result of one CLI invocation. `main.mbt` prints the streams and exits with
/// `code`; tests call `run_cli` directly.
pub(all) struct CliOutcome {
  code : Int32
  stdout : String
  stderr : String
}

///|
pub fn outcome(code : Int32, stdout : String, stderr : String) -> CliOutcome {
  { code, stdout, stderr }
}

///|
pub fn ok_out(stdout : String) -> CliOutcome {
  { code: 0, stdout, stderr: "" }
}

///|
pub fn fail_out(code : Int32, message : String) -> CliOutcome {
  { code, stdout: "", stderr: message + "\n" }
}

///|
fn usage_for(command : String) -> String {
  match command {
    "rewrite" =>
      "usage: liwensg rewrite (-l <LANG> | --rules <PATH|builtin:ID>) (-p <PATTERN> -r <REWRITE> | --rules <SPEC>) [--fix|--dry-run] [--check] [--fixpoint] [--max-iter N] [--no-incremental] [--no-syntax-guard] [--type-guard] [--allow-partial] [--cert PATH] [--format pretty|diff|json|sarif|github] [--no-ignore] [--glob G] <TARGET...>"
    "rollback" =>
      "usage: liwensg rollback <tx_id_or_cert_path> [--force] [--workspace DIR]"
    "scan" =>
      "usage: liwensg scan [-l <LANG>] [-p <PATTERN>] [--rules <PATH|builtin:ID>] [--strictness smart|cst|ast|relaxed|signature] [--format pretty|json|sarif|github] [-o PATH] [--no-ignore] [--glob G] <TARGET...>"
    "test" =>
      "usage: liwensg test --rules <PATH|builtin:moonbit-1.0>"
    "dump" =>
      "usage: liwensg dump -l <LANG> [--expr] [--trivia] (<CODE> | --file <PATH>)"
    _ => "usage: liwensg <rewrite|rollback|scan|test|dump> [options]"
  }
}

///|
fn resolve_workspace(args : CliArgs, cwd : String) -> String {
  let raw = match args.workspace {
    Some(path) => path
    None => cwd
  }
  let abs = if @liwensg_native.path_is_absolute(raw) {
    @liwensg_native.lexical_normalize(raw)
  } else {
    @liwensg_native.lexical_normalize(@liwensg_native.path_join(cwd, raw))
  }
  match @liwensg_native.realpath_or_empty(abs) {
    "" => abs
    value => value
  }
}

///|
/// Run one CLI invocation. `cwd` is the process working directory; every
/// relative path is resolved against it (or against `--workspace`).
pub fn run_cli(argv : Array[String], cwd : String) -> CliOutcome {
  match parse_cli_args(argv) {
    Err(message) => fail_out(2, "liwensg: " + message)
    Ok(args) => {
      if args.help {
        return ok_out(usage_for(args.command))
      }
      let root = resolve_workspace(args, cwd)
      match args.command {
        "rewrite" => cmd_rewrite(args, root)
        "rollback" => cmd_rollback(args, root)
        "scan" => cmd_scan(args, root)
        "test" => cmd_test(args, root)
        "dump" => cmd_dump(args, root)
        _ => fail_out(2, "liwensg: unknown subcommand \"" + args.command + "\"")
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Shared helpers for the command implementations
// ---------------------------------------------------------------------------

///|
/// Compile every rule in `configs`, mapping schema errors to exit code 2.
fn compile_rules(
  engine : @engine.Engine,
  configs : Array[@rule.RuleConfig],
) -> Result[Array[@matcher.CompiledRule], CliOutcome] {
  let out : Array[@matcher.CompiledRule] = Array()
  for config in configs {
    let compiled = engine.compile_rule(config) catch {
      e => return Err(fail_out(2, "liwensg: " + Show::to_string(e)))
    }
    out.push(compiled)
  }
  Ok(out)
}

///|
/// Compile an inline pattern for every language present in `sources`.
fn compile_patterns(
  engine : @engine.Engine,
  args : CliArgs,
  sources : Array[SourceFile],
) -> Result[Array[@matcher.CompiledRule], CliOutcome] {
  let pattern = match args.pattern {
    Some(value) => value
    None => return Err(fail_out(2, "liwensg: --pattern is required without --rules"))
  }
  let strictness = match strictness_from_name(args.strictness) {
    Some(value) => value
    None => {
      return Err(
        fail_out(2, "liwensg: unknown strictness \"" + args.strictness + "\""),
      )
    }
  }
  let out : Array[@matcher.CompiledRule] = Array()
  let seen : Map[String, Bool] = Map([])
  for source in sources {
    let key = source.lang.name()
    if seen.contains(key) {
      continue
    }
    seen.set(key, true)
    let compiled = match args.rewrite {
      Some(template) =>
        engine.compile_pattern(
          lang=source.lang,
          pattern=pattern,
          strictness~,
          rewrite=template,
        ) catch {
          e => return Err(fail_out(2, "liwensg: " + Show::to_string(e)))
        }
      None =>
        engine.compile_pattern(
          lang=source.lang,
          pattern=pattern,
          strictness~,
        ) catch {
          e => return Err(fail_out(2, "liwensg: " + Show::to_string(e)))
        }
    }
    out.push(compiled)
  }
  Ok(out)
}

///|
/// Resolve `--rules` / `--pattern` into compiled rules.
fn prepare_rules(
  engine : @engine.Engine,
  args : CliArgs,
  root : String,
  sources : Array[SourceFile],
) -> Result[Array[@matcher.CompiledRule], CliOutcome] {
  match args.rules {
    Some(spec) =>
      match load_rules_spec(spec, root) {
        Ok(configs) => compile_rules(engine, configs)
        Err(message) => Err(fail_out(2, "liwensg: " + message))
      }
    None => compile_patterns(engine, args, sources)
  }
}

///|
fn fixpoint_config(args : CliArgs) -> @rewriter.FixpointConfig {
  let base = @rewriter.FixpointConfig::default()
  {
    ..base,
    max_iterations: if args.fixpoint {
      args.max_iter
    } else {
      1
    },
    enforce_syntax_guard: args.syntax_guard,
    enable_incremental: args.incremental,
  }
}

///|
fn has_cycle_or_growth(prepared : @tx.PreparedTx) -> Bool {
  for diagnostic in prepared.diagnostics() {
    if diagnostic.stop_reason == "cycle_detected" ||
      diagnostic.stop_reason == "growth_limit_exceeded" {
      return true
    }
  }
  false
}

///|
fn rejection_count(prepared : @tx.PreparedTx) -> Int {
  let mut count = 0
  for entry in prepared.certificate.entries {
    count = count + entry.rejected_edits.length()
  }
  count.to_int()
}

///|
fn prepared_changed(prepared : @tx.PreparedTx) -> Bool {
  for entry in prepared.certificate.entries {
    if entry.before_hash != entry.after_hash {
      return true
    }
  }
  for diagnostic in prepared.diagnostics() {
    if diagnostic.changed {
      return true
    }
  }
  false
}

///|
fn all_rejected(prepared : @tx.PreparedTx) -> Array[@tx.RejectedEditInfo] {
  let out : Array[@tx.RejectedEditInfo] = Array()
  for entry in prepared.certificate.entries {
    for rejected in entry.rejected_edits {
      out.push(rejected)
    }
  }
  out
}

///|
fn write_output_file(root : String, path : String, text : String) -> Result[Unit, String] {
  let abs = if @liwensg_native.path_is_absolute(path) {
    @liwensg_native.lexical_normalize(path)
  } else {
    @liwensg_native.lexical_normalize(@liwensg_native.path_join(root, path))
  }
  @liwensg_native.atomic_write_text(
    abs,
    text,
    "cli-" + @liwensg_native.now_nanos().to_string(),
  ) catch {
    e => return Err("cannot write " + path + ": " + Show::to_string(e))
  }
  Ok(())
}
