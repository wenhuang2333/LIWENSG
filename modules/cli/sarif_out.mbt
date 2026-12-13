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

// ---------------------------------------------------------------------------
// OASIS SARIF 2.1.0 builder
// ---------------------------------------------------------------------------
//
// `Derk2006/sarifkit@0.1.3` was evaluated first (see doc 06 §2). Its typed model
// has no `byteOffset` / `byteLength`, `region.snippet`, `results[].fixes` or
// `invocations[].toolExecutionNotifications`, all of which are mandatory for the
// LIWENSG report contract. This module therefore emits the complete OASIS
// document directly with the zero-dependency `moonbitlang/core/json` codec.

///|
/// Metadata for one SARIF rule descriptor.
pub(all) struct SarifRuleMeta {
  id : String
  short_description : String
  help_markdown : String?
  help_uri : String?
  default_level : String
}

///|
pub const SARIF_SCHEMA : String = "https://json.schemastore.org/sarif-2.1.0.json"

///|
pub const LIWENSG_INFORMATION_URI : String = "https://github.com/zhanshishan/liwensg"

///|
fn sarif_region_common(
  hit : ScanMatch,
  include_snippet : Bool,
) -> @json.Json {
  let fields : Array[(String, @json.Json)] = [
    ("startLine", jnum32(hit.start_line)),
    ("startColumn", jnum32(hit.start_col)),
    ("endLine", jnum32(hit.end_line)),
    ("endColumn", jnum32(hit.end_col)),
    ("byteOffset", jnum32(hit.byte_offset)),
    ("byteLength", jnum32(hit.byte_length)),
  ]
  if include_snippet {
    fields.push(("snippet", jobj([("text", jstr(hit.matched_text))])))
  }
  jobj(fields)
}

///|
fn sarif_artifact_location(file : String) -> @json.Json {
  jobj([("uri", jstr(file))])
}

///|
fn sarif_physical_location(hit : ScanMatch) -> @json.Json {
  jobj([
    ("artifactLocation", sarif_artifact_location(hit.file)),
    ("region", sarif_region_common(hit, true)),
  ])
}

///|
fn sarif_fix(hit : ScanMatch, replacement : String) -> @json.Json {
  let replacement_json = jobj([
    ("deletedRegion", sarif_region_common(hit, false)),
    ("insertedContent", jobj([("text", jstr(replacement))])),
  ])
  jobj([
    ("description", jobj([("text", jstr("Apply fix for " + hit.rule_id))])),
    (
      "artifactChanges",
      jarr([
        jobj([
          ("artifactLocation", sarif_artifact_location(hit.file)),
          ("replacements", jarr([replacement_json])),
        ]),
      ]),
    ),
  ])
}

///|
fn sarif_text_region(line : Int32, column : Int32) -> @json.Json {
  jobj([("startLine", jnum32(line)), ("startColumn", jnum32(column))])
}

///|
fn sarif_result(
  hit : ScanMatch,
  rule_index : Int,
) -> @json.Json {
  let fields : Array[(String, @json.Json)] = [
    ("ruleId", jstr(hit.rule_id)),
    ("ruleIndex", jnum(rule_index)),
    ("level", jstr(sarif_level(hit.severity))),
    ("message", jobj([("text", jstr(hit.message))])),
    (
      "locations",
      jarr([
        jobj([("physicalLocation", sarif_physical_location(hit))]),
      ]),
    ),
  ]
  match hit.fix {
    Some(replacement) => fields.push(("fixes", jarr([sarif_fix(hit, replacement)])))
    None => ()
  }
  jobj(fields)
}

///|
fn sarif_rule_meta_json(meta : SarifRuleMeta) -> @json.Json {
  let fields : Array[(String, @json.Json)] = [
    ("id", jstr(meta.id)),
    ("shortDescription", jobj([("text", jstr(meta.short_description))])),
    ("defaultConfiguration", jobj([("level", jstr(meta.default_level))])),
  ]
  match meta.help_markdown {
    Some(text) =>
      fields.push(("help", jobj([("text", jstr(text)), ("markdown", jstr(text))])))
    None => ()
  }
  match meta.help_uri {
    Some(uri) => fields.push(("helpUri", jstr(uri)))
    None => ()
  }
  jobj(fields)
}

///|
fn sarif_rejection_notification(rejected : @tx.RejectedEditInfo) -> @json.Json {
  jobj([
    ("level", jstr("warning")),
    (
      "message",
      jobj([
        (
          "text",
          jstr(
            "rejected edit from " +
            rejected.rule_id +
            ": " +
            rejected.reason,
          ),
        ),
      ]),
    ),
    ("descriptor", jobj([("id", jstr("LIWENSG_GUARD_REJECT"))])),
    (
      "properties",
      jobj([
        ("tier", jstr(rejected.tier.name())),
        ("rule_id", jstr(rejected.rule_id)),
        ("reason", jstr(rejected.reason)),
        ("start_line", jnum32(rejected.start_line)),
        ("end_line", jnum32(rejected.end_line)),
      ]),
    ),
  ])
}

///|
/// Build a complete SARIF 2.1.0 document.
pub fn build_sarif(
  matches : Array[ScanMatch],
  rules : Array[SarifRuleMeta],
  rejected : Array[@tx.RejectedEditInfo],
) -> String {
  let rule_json : Array[@json.Json] = Array()
  for rule in rules {
    rule_json.push(sarif_rule_meta_json(rule))
  }
  let result_json : Array[@json.Json] = Array()
  for one_match in matches {
    let mut index = 0
    for i = 0; i < rules.length(); i = i + 1 {
      if rules[i].id == one_match.rule_id {
        index = i
      }
    }
    result_json.push(sarif_result(one_match, index))
  }
  let notifications : Array[@json.Json] = Array()
  for item in rejected {
    notifications.push(sarif_rejection_notification(item))
  }
  let invocation = jobj([
    ("executionSuccessful", jbool(true)),
    ("toolExecutionNotifications", jarr(notifications)),
  ])
  let driver = jobj([
    ("name", jstr("liwensg")),
    ("version", jstr(@tx.ENGINE_VERSION)),
    ("informationUri", jstr(LIWENSG_INFORMATION_URI)),
    ("rules", jarr(rule_json)),
  ])
  let run = jobj([
    ("tool", jobj([("driver", driver)])),
    ("results", jarr(result_json)),
    ("invocations", jarr([invocation])),
  ])
  let document = jobj([
    ("$schema", jstr(SARIF_SCHEMA)),
    ("version", jstr("2.1.0")),
    ("runs", jarr([run])),
  ])
  document.stringify(indent=2)
}

///|
/// Convert a rule config into SARIF descriptor metadata.
pub fn sarif_meta_of_rule(config : @rule.RuleConfig) -> SarifRuleMeta {
  {
    id: config.id,
    short_description: if config.message == "" {
      config.id
    } else {
      config.message
    },
    help_markdown: config.note,
    help_uri: config.url,
    default_level: sarif_level(config.severity),
  }
}

///|
/// Synthetic descriptor for an inline `--pattern` invocation.
pub fn sarif_meta_of_pattern(rule_id : String, pattern : String) -> SarifRuleMeta {
  {
    id: rule_id,
    short_description: "inline pattern " + pattern,
    help_markdown: Some("Inline LIWENSG pattern: `" + pattern + "`"),
    help_uri: None,
    default_level: "warning",
  }
}

///|
/// Build a SARIF region for a rejected edit notification helper.
pub fn sarif_rejected_location(rejected : @tx.RejectedEditInfo) -> @json.Json {
  jobj([
    ("physicalLocation", jobj([
      ("artifactLocation", sarif_artifact_location("")),
      ("region", sarif_text_region(rejected.start_line, 1)),
    ])),
  ])
}
