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
/// One resolved search hit with every coordinate system a reporter needs.
pub(all) struct ScanMatch {
  file : String
  rule_id : String
  severity : @rule.Severity
  message : String
  span : @cst.ByteSpan
  start_line : Int32
  start_col : Int32
  end_line : Int32
  end_col : Int32
  byte_offset : Int32
  byte_length : Int32
  matched_text : String
  fix : String?
  captures : Array[(String, String)]
}

///|
/// SARIF 2.1.0 result level for a rule severity.
pub fn sarif_level(severity : @rule.Severity) -> String {
  match severity {
    @rule.Severity::Error => "error"
    @rule.Severity::Warning => "warning"
    @rule.Severity::Info | @rule.Severity::Hint => "note"
    @rule.Severity::Off => "none"
  }
}

///|
/// GitHub workflow command level for a rule severity.
pub fn github_level(severity : @rule.Severity) -> String {
  match severity {
    @rule.Severity::Error => "error"
    @rule.Severity::Warning => "warning"
    _ => "notice"
  }
}

///|
fn github_escape_message(text : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < text.length(); i = i + 1 {
    let c = text.get_char(i).unwrap()
    if c == '%' {
      buf.write_string("%25")
    } else if c == '\r' {
      buf.write_string("%0D")
    } else if c == '\n' {
      buf.write_string("%0A")
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn github_escape_property(text : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < text.length(); i = i + 1 {
    let c = text.get_char(i).unwrap()
    if c == '%' {
      buf.write_string("%25")
    } else if c == '\r' {
      buf.write_string("%0D")
    } else if c == '\n' {
      buf.write_string("%0A")
    } else if c == ':' {
      buf.write_string("%3A")
    } else if c == ',' {
      buf.write_string("%2C")
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// GitHub Actions annotation lines (`::error file=...,line=...::message`).
pub fn render_github_annotations(matches : Array[ScanMatch]) -> String {
  let buf = StringBuilder()
  for m in matches {
    buf.write_string("::")
    buf.write_string(github_level(m.severity))
    buf.write_string(" file=")
    buf.write_string(github_escape_property(m.file))
    buf.write_string(",line=")
    buf.write_string(m.start_line.to_string())
    buf.write_string(",col=")
    buf.write_string(m.start_col.to_string())
    buf.write_string(",endLine=")
    buf.write_string(m.end_line.to_string())
    buf.write_string(",endColumn=")
    buf.write_string(m.end_col.to_string())
    buf.write_string(",title=")
    buf.write_string(github_escape_property(m.rule_id))
    buf.write_string("::")
    buf.write_string(github_escape_message(m.message))
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
/// Human-readable scan report.
pub fn render_scan_pretty(
  matches : Array[ScanMatch],
  files_scanned : Int,
  truncated : Bool,
) -> String {
  let buf = StringBuilder()
  for m in matches {
    buf.write_string(m.file)
    buf.write_string(":")
    buf.write_string(m.start_line.to_string())
    buf.write_string(":")
    buf.write_string(m.start_col.to_string())
    buf.write_string("  ")
    buf.write_string(sarif_level(m.severity))
    buf.write_string("  ")
    buf.write_string(m.rule_id)
    buf.write_string("  ")
    buf.write_string(m.message)
    buf.write_string("\n")
  }
  buf.write_string(
    "scanned " +
    files_scanned.to_string() +
    " file(s), " +
    matches.length().to_string() +
    " match(es)" +
    (if truncated {
      " (truncated)"
    } else {
      ""
    }) +
    "\n",
  )
  buf.to_string()
}

///|
/// Machine-readable scan document (`--format json`).
pub fn render_scan_json(
  matches : Array[ScanMatch],
  files_scanned : Int,
  truncated : Bool,
) -> String {
  let items : Array[@json.Json] = Array()
  for m in matches {
    let captures : Array[(String, @json.Json)] = Array()
    for capture in m.captures {
      captures.push((capture.0, jstr(capture.1)))
    }
    let fields : Array[(String, @json.Json)] = [
      ("file", jstr(m.file)),
      ("rule_id", jstr(m.rule_id)),
      ("severity", jstr(m.severity.name())),
      ("message", jstr(m.message)),
      ("start_line", jnum32(m.start_line)),
      ("start_col", jnum32(m.start_col)),
      ("end_line", jnum32(m.end_line)),
      ("end_col", jnum32(m.end_col)),
      ("byte_offset", jnum32(m.byte_offset)),
      ("byte_length", jnum32(m.byte_length)),
      ("matched_text", jstr(m.matched_text)),
      ("captures", jobj(captures)),
    ]
    match m.fix {
      Some(text) => fields.push(("fix", jstr(text)))
      None => ()
    }
    items.push(jobj(fields))
  }
  let document = jobj([
    ("matches", jarr(items)),
    ("files_scanned", jnum(files_scanned)),
    ("truncated", jbool(truncated)),
  ])
  document.stringify(indent=2)
}
