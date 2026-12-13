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
const SCAN_MATCH_LIMIT : Int32 = 10_000

///|
fn scan_match_fix(
  config : @rule.RuleConfig,
  tree : @cst.CstTree,
  captures : Map[String, @matcher.Capture],
) -> String? {
  match config.fix {
    Some(template) => Some(@rewriter.render_message(template, tree, captures))
    None => None
  }
}

///|
fn captures_to_pairs(
  tree : @cst.CstTree,
  captures : Map[String, @matcher.Capture],
) -> Array[(String, String)] {
  let out : Array[(String, String)] = Array()
  for name, capture in captures {
    out.push((name, @rewriter.capture_text(capture, tree)))
  }
  out.sort_by(fn(a, b) {
    let cmp = a.0.compare(b.0)
    cmp
  })
  out
}

///|
fn compare_scan_matches(a : ScanMatch, b : ScanMatch) -> Int32 {
  let file_cmp = a.file.compare(b.file)
  if file_cmp != 0 {
    file_cmp
  } else {
    a.byte_offset.compare(b.byte_offset)
  }
}

///|
pub fn cmd_scan(args : CliArgs, root : String) -> CliOutcome {
  let engine = match build_engine() {
    Ok(engine) => engine
    Err(message) => return fail_out(2, "liwensg: " + message)
  }
  let sources = match collect_sources(root, args) {
    Ok(sources) => sources
    Err(message) => return fail_out(2, "liwensg: " + message)
  }
  if args.pattern is None && args.rules is None {
    return fail_out(2, "liwensg: scan requires --pattern or --rules")
  }
  let rules = match prepare_rules(engine, args, root, sources) {
    Ok(rules) => rules
    Err(outcome) => return outcome
  }
  let configs : Map[String, @rule.RuleConfig] = Map([])
  for rule in rules {
    configs.set(rule.id(), rule.config())
  }
  let matches : Array[ScanMatch] = Array()
  let mut truncated = false
  for source in sources {
    if matches.length() >= SCAN_MATCH_LIMIT {
      truncated = true
      break
    }
    let applicable : Array[@matcher.CompiledRule] = Array()
    for rule in rules {
      if rule.language() == source.lang {
        applicable.push(rule)
      }
    }
    if applicable.is_empty() {
      continue
    }
    let tree = engine.parse(lang=source.lang, source=source.bytes) catch {
      e => return fail_out(2, "liwensg: " + Show::to_string(e))
    }
    let index = @cst.LineIndex::from_bytes(source.bytes)
    for hit in engine.search_tree(tree, applicable) {
      if matches.length() >= SCAN_MATCH_LIMIT {
        truncated = true
        break
      }
      let (start_line, start_col) = index.byte_to_utf16_pos(hit.span.start)
      let (end_line, end_col) = index.byte_to_utf16_pos(hit.span.end)
      let config = match configs.get(hit.rule_id) {
        Some(value) => value
        None =>
          @rule.RuleConfig::new(
            hit.rule_id,
            source.lang,
            @rule.RuleNode::kind(""),
          )
      }
      matches.push({
        file: source.path,
        rule_id: hit.rule_id,
        severity: hit.severity,
        message: hit.message,
        span: hit.span,
        start_line,
        start_col,
        end_line,
        end_col,
        byte_offset: hit.span.start,
        byte_length: hit.span.length(),
        matched_text: hit.text,
        fix: scan_match_fix(config, tree, hit.captures),
        captures: captures_to_pairs(tree, hit.captures),
      })
    }
  }
  matches.sort_by(compare_scan_matches)
  let mut has_error = false
  for one_match in matches {
    if one_match.severity == @rule.Severity::Error {
      has_error = true
    }
  }
  let rules_meta : Array[SarifRuleMeta] = Array()
  let seen_rules : Map[String, Bool] = Map([])
  for rule in rules {
    if !seen_rules.contains(rule.id()) {
      seen_rules.set(rule.id(), true)
      rules_meta.push(sarif_meta_of_rule(rule.config()))
    }
  }
  let report = match args.format {
    "json" => render_scan_json(matches, sources.length(), truncated)
    "sarif" => build_sarif(matches, rules_meta, [])
    "github" => render_github_annotations(matches)
    _ => render_scan_pretty(matches, sources.length(), truncated)
  }
  let code = if has_error { 1 } else { 0 }
  match args.output {
    Some(path) =>
      match write_output_file(root, path, report) {
        Ok(_) => outcome(code, "liwensg: wrote " + path + "\n", "")
        Err(message) => fail_out(2, "liwensg: " + message)
      }
    None => outcome(code, report, "")
  }
}
