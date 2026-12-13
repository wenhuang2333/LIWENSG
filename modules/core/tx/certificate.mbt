///|
/// Which conservation gate rejected an edit.
#derive(Eq, @debug.Debug)
pub(all) enum RejectTier {
  Tier1Syntax
  Tier2Type
  BudgetExceeded
}

///|
pub fn RejectTier::name(self : RejectTier) -> String {
  match self {
    Tier1Syntax => "Tier1Syntax"
    Tier2Type => "Tier2Type"
    BudgetExceeded => "BudgetExceeded"
  }
}

///|
pub fn RejectTier::from_name(name : StringView) -> RejectTier {
  match name {
    "Tier2Type" => Tier2Type
    "BudgetExceeded" => BudgetExceeded
    _ => Tier1Syntax
  }
}

///|
/// Auditable description of one rejected edit.
pub(all) struct RejectedEditInfo {
  rule_id : String
  tier : RejectTier
  span : @cst.ByteSpan
  start_line : Int32
  end_line : Int32
  original_snippet : String
  attempted_snippet : String
  reason : String
}

///|
/// Per-file transaction evidence.
pub(all) struct FileTxEntry {
  path : String
  lang : @cst.LangId
  before_hash : String
  after_hash : String
  baseline_syntax_errors : Int32
  final_syntax_errors : Int32
  iterations : Int32
  used_incremental : Bool
  applied_count : Int32
  rejected_edits : Array[RejectedEditInfo]
  unified_diff : String
  reverse_hunks : Array[ReverseByteHunk]
}

///|
/// Deterministic, auditable transaction certificate.
pub(all) struct PatchCertificate {
  schema_version : String
  tx_id : String
  created_at_unix : Int64
  engine_version : String
  workspace_root : String
  rule_ids : Array[String]
  tier1_syntax_guard : Bool
  tier2_type_oracle : String?
  tier2_verified : Bool
  tier2_checks_used : Int32
  entries : Array[FileTxEntry]
}

///|
pub const CERT_SCHEMA_VERSION : String = "liwensg.cert/v1"

///|
pub const ENGINE_VERSION : String = "0.1.0"

// ---------------------------------------------------------------------------
// JSON serialization
// ---------------------------------------------------------------------------

///|
fn json_string(value : String) -> @json.Json {
  @json.Json::string(value)
}

///|
fn json_int(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn json_int64(value : Int64) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn json_bool(value : Bool) -> @json.Json {
  @json.Json::boolean(value)
}

///|
fn json_object(pairs : Array[(String, @json.Json)]) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  for pair in pairs {
    map.set(pair.0, pair.1)
  }
  @json.Json::object(map)
}

///|
fn json_string_array(values : Array[String]) -> @json.Json {
  let out : Array[@json.Json] = Array()
  for value in values {
    out.push(json_string(value))
  }
  @json.Json::array(out)
}

///|
fn span_to_json(span : @cst.ByteSpan) -> @json.Json {
  json_object([("start", json_int(span.start)), ("end", json_int(span.end))])
}

///|
fn reject_tier_to_json(tier : RejectTier) -> @json.Json {
  json_string(tier.name())
}

///|
fn rejected_edit_to_json(info : RejectedEditInfo) -> @json.Json {
  json_object([
    ("rule_id", json_string(info.rule_id)),
    ("tier", reject_tier_to_json(info.tier)),
    ("span", span_to_json(info.span)),
    ("start_line", json_int(info.start_line)),
    ("end_line", json_int(info.end_line)),
    ("original_snippet", json_string(info.original_snippet)),
    ("attempted_snippet", json_string(info.attempted_snippet)),
    ("reason", json_string(info.reason)),
  ])
}

///|
fn reverse_hunk_to_json(hunk : ReverseByteHunk) -> @json.Json {
  json_object([
    ("new_start", json_int(hunk.new_start)),
    ("new_end", json_int(hunk.new_end)),
    ("original_bytes_b64", json_string(hunk.original_bytes_b64)),
  ])
}

///|
fn file_entry_to_json(entry : FileTxEntry) -> @json.Json {
  let rejected : Array[@json.Json] = Array()
  for info in entry.rejected_edits {
    rejected.push(rejected_edit_to_json(info))
  }
  let hunks : Array[@json.Json] = Array()
  for hunk in entry.reverse_hunks {
    hunks.push(reverse_hunk_to_json(hunk))
  }
  json_object([
    ("path", json_string(entry.path)),
    ("lang", json_string(entry.lang.name())),
    ("before_hash", json_string(entry.before_hash)),
    ("after_hash", json_string(entry.after_hash)),
    ("baseline_syntax_errors", json_int(entry.baseline_syntax_errors)),
    ("final_syntax_errors", json_int(entry.final_syntax_errors)),
    ("iterations", json_int(entry.iterations)),
    ("used_incremental", json_bool(entry.used_incremental)),
    ("applied_count", json_int(entry.applied_count)),
    ("rejected_edits", @json.Json::array(rejected)),
    ("unified_diff", json_string(entry.unified_diff)),
    ("reverse_hunks", @json.Json::array(hunks)),
  ])
}

///|
pub fn PatchCertificate::to_json(self : PatchCertificate) -> @json.Json {
  let entries : Array[@json.Json] = Array()
  for entry in self.entries {
    entries.push(file_entry_to_json(entry))
  }
  let rule_ids = json_string_array(self.rule_ids)
  let oracle = match self.tier2_type_oracle {
    Some(value) => json_string(value)
    None => @json.Json::null()
  }
  json_object([
    ("schema_version", json_string(self.schema_version)),
    ("tx_id", json_string(self.tx_id)),
    ("created_at_unix", json_int64(self.created_at_unix)),
    ("engine_version", json_string(self.engine_version)),
    ("workspace_root", json_string(self.workspace_root)),
    ("rule_ids", rule_ids),
    ("tier1_syntax_guard", json_bool(self.tier1_syntax_guard)),
    ("tier2_type_oracle", oracle),
    ("tier2_verified", json_bool(self.tier2_verified)),
    ("tier2_checks_used", json_int(self.tier2_checks_used)),
    ("entries", @json.Json::array(entries)),
  ])
}

///|
pub fn PatchCertificate::to_json_string(
  self : PatchCertificate,
  indent~ : Int32 = 2,
) -> String {
  self.to_json().stringify(indent~)
}

// ---------------------------------------------------------------------------
// JSON deserialization
// ---------------------------------------------------------------------------

///|
fn decode_fail(detail : String) -> TxError {
  TxError::InvalidCertificate(detail)
}

///|
fn as_object(json : @json.Json) -> Map[String, @json.Json] raise TxError {
  match json {
    @json.Json::Object(map) => map
    _ => raise decode_fail("expected a JSON object")
  }
}

///|
fn require_field(
  map : Map[String, @json.Json],
  key : String,
) -> @json.Json raise TxError {
  match map.get(key) {
    Some(value) => value
    None => raise decode_fail("missing field \"" + key + "\"")
  }
}

///|
fn as_string(json : @json.Json) -> String raise TxError {
  match json {
    @json.Json::String(value) => value
    _ => raise decode_fail("expected a JSON string")
  }
}

///|
fn as_int(json : @json.Json) -> Int32 raise TxError {
  match json {
    @json.Json::Number(value, ..) => value.to_int()
    _ => raise decode_fail("expected a JSON number")
  }
}

///|
fn as_int64(json : @json.Json) -> Int64 raise TxError {
  match json {
    @json.Json::Number(value, ..) => value.to_int64()
    _ => raise decode_fail("expected a JSON number")
  }
}

///|
fn as_bool(json : @json.Json) -> Bool raise TxError {
  match json {
    @json.Json::True => true
    @json.Json::False => false
    _ => raise decode_fail("expected a JSON boolean")
  }
}

///|
fn decode_string_value(json : @json.Json) -> String raise TxError {
  as_string(json)
}

///|
fn as_array(json : @json.Json) -> Array[@json.Json] raise TxError {
  match json {
    @json.Json::Array(values) => values
    _ => raise decode_fail("expected a JSON array")
  }
}

///|
fn as_optional_string(json : @json.Json) -> String? raise TxError {
  match json {
    @json.Json::Null => None
    @json.Json::String(value) => Some(value)
    _ => raise decode_fail("expected a string or null")
  }
}

///|
fn span_from_json(json : @json.Json) -> @cst.ByteSpan raise TxError {
  let map = as_object(json)
  let start = as_int(require_field(map, "start"))
  let end = as_int(require_field(map, "end"))
  @cst.ByteSpan::new(start, end)
}

///|
fn rejected_edit_from_json(json : @json.Json) -> RejectedEditInfo raise TxError {
  let map = as_object(json)
  let tier_name = as_string(require_field(map, "tier"))
  {
    rule_id: as_string(require_field(map, "rule_id")),
    tier: RejectTier::from_name(tier_name[:]),
    span: span_from_json(require_field(map, "span")),
    start_line: as_int(require_field(map, "start_line")),
    end_line: as_int(require_field(map, "end_line")),
    original_snippet: as_string(require_field(map, "original_snippet")),
    attempted_snippet: as_string(require_field(map, "attempted_snippet")),
    reason: as_string(require_field(map, "reason")),
  }
}

///|
fn reverse_hunk_from_json(json : @json.Json) -> ReverseByteHunk raise TxError {
  let map = as_object(json)
  {
    new_start: as_int(require_field(map, "new_start")),
    new_end: as_int(require_field(map, "new_end")),
    original_bytes_b64: as_string(require_field(map, "original_bytes_b64")),
  }
}

///|
fn[T] array_map(
  values : Array[@json.Json],
  f : (@json.Json) -> T raise TxError,
) -> Array[T] raise TxError {
  let out : Array[T] = Array()
  for value in values {
    out.push(f(value))
  }
  out
}

///|
fn file_entry_from_json(json : @json.Json) -> FileTxEntry raise TxError {
  let map = as_object(json)
  let lang_name = as_string(require_field(map, "lang"))
  let rejected = array_map(
    as_array(require_field(map, "rejected_edits")),
    rejected_edit_from_json,
  )
  let hunks = array_map(
    as_array(require_field(map, "reverse_hunks")),
    reverse_hunk_from_json,
  )
  {
    path: as_string(require_field(map, "path")),
    lang: @cst.LangId::from_name(lang_name),
    before_hash: as_string(require_field(map, "before_hash")),
    after_hash: as_string(require_field(map, "after_hash")),
    baseline_syntax_errors: as_int(require_field(map, "baseline_syntax_errors")),
    final_syntax_errors: as_int(require_field(map, "final_syntax_errors")),
    iterations: as_int(require_field(map, "iterations")),
    used_incremental: as_bool(require_field(map, "used_incremental")),
    applied_count: as_int(require_field(map, "applied_count")),
    rejected_edits: rejected,
    unified_diff: as_string(require_field(map, "unified_diff")),
    reverse_hunks: hunks,
  }
}

///|
pub fn PatchCertificate::from_json(
  json : @json.Json,
) -> PatchCertificate raise TxError {
  let map = as_object(json)
  let schema = as_string(require_field(map, "schema_version"))
  if schema != CERT_SCHEMA_VERSION {
    raise decode_fail("unsupported schema_version \"" + schema + "\"")
  }
  let entries = array_map(
    as_array(require_field(map, "entries")),
    file_entry_from_json,
  )
  {
    schema_version: schema,
    tx_id: as_string(require_field(map, "tx_id")),
    created_at_unix: as_int64(require_field(map, "created_at_unix")),
    engine_version: as_string(require_field(map, "engine_version")),
    workspace_root: as_string(require_field(map, "workspace_root")),
    rule_ids: array_map(
      as_array(require_field(map, "rule_ids")),
      decode_string_value,
    ),
    tier1_syntax_guard: as_bool(require_field(map, "tier1_syntax_guard")),
    tier2_type_oracle: as_optional_string(
      require_field(map, "tier2_type_oracle"),
    ),
    tier2_verified: as_bool(require_field(map, "tier2_verified")),
    tier2_checks_used: as_int(require_field(map, "tier2_checks_used")),
    entries,
  }
}

///|
/// Parse a certificate JSON document.
pub fn parse_certificate_json(
  text : StringView,
) -> PatchCertificate raise TxError {
  let json = @json.parse(text) catch {
    e => raise decode_fail("malformed JSON: " + e.to_string())
  }
  PatchCertificate::from_json(json)
}

// ---------------------------------------------------------------------------
// Prepared transaction
// ---------------------------------------------------------------------------

///|
/// Per-file preview diagnosis. It is intentionally stringly typed so the core
/// `tx` package does not depend on the rewriter's stop-reason enum.
pub(all) struct FilePreviewDiagnostic {
  path : String
  stop_reason : String
  changed : Bool
  rejected_count : Int32
}

///|
/// A fully-materialised, in-memory preview. Nothing has touched the disk.
pub struct PreparedTx {
  certificate : PatchCertificate
  priv staged_bytes : Map[String, Bytes]
  priv diagnostics : Array[FilePreviewDiagnostic]
}

///|
pub fn PreparedTx::new(
  certificate : PatchCertificate,
  staged_bytes : Map[String, Bytes],
) -> PreparedTx {
  { certificate, staged_bytes, diagnostics: [], }
}

///|
pub fn PreparedTx::with_diagnostics(
  certificate : PatchCertificate,
  staged_bytes : Map[String, Bytes],
  diagnostics : Array[FilePreviewDiagnostic],
) -> PreparedTx {
  { certificate, staged_bytes, diagnostics, }
}

///|
/// Per-file fixpoint stop reasons and rejection counts, used by the CLI exit
/// code contract and by the MCP preview response.
pub fn PreparedTx::diagnostics(
  self : PreparedTx,
) -> Array[FilePreviewDiagnostic] {
  self.diagnostics.copy()
}

///|
pub fn PreparedTx::staged_bytes(self : PreparedTx) -> Map[String, Bytes] {
  self.staged_bytes.copy()
}

///|
/// Optimistic-lock expectation map: path -> pre-edit hash.
pub fn PreparedTx::expected_hashes(self : PreparedTx) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  for entry in self.certificate.entries {
    out.set(entry.path, entry.before_hash)
  }
  out
}
