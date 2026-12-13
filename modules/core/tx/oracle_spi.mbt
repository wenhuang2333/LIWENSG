///|
/// Severity of a semantic diagnostic produced by an external oracle.
#derive(Eq, @debug.Debug)
pub(all) enum OracleSeverity {
  Error
  Warning
}

///|
/// One language-agnostic compiler diagnostic. Lines and columns are 1-based.
pub(all) struct SemanticDiagnostic {
  file : String
  start_line : Int32
  start_col : Int32
  end_line : Int32
  end_col : Int32
  severity : OracleSeverity
  code : String?
  message : String
}

///|
/// Failure modes of an external semantic oracle.
#derive(@debug.Debug)
pub(all) suberror OracleError {
  ExecutionFailed(String)
  Timeout(Int32)
  ParseDiagnosticFailed(String)
}

///|
pub impl Show for OracleError with fn output(self, logger) {
  match self {
    ExecutionFailed(detail) => logger.write_string("oracle failed: " + detail)
    Timeout(ms) => logger.write_string("oracle timed out after " + ms.to_string() + "ms")
    ParseDiagnosticFailed(detail) =>
      logger.write_string("failed to parse oracle diagnostics: " + detail)
  }
}

///|
/// External semantic / type checker SPI. The core algorithms depend only on
/// this trait; concrete process-backed implementations live outside `core`.
pub(open) trait SemanticOracle {
  fn name(Self) -> String
  fn check(
    Self,
    workspace_root : String,
    staged_files : Map[String, Bytes],
  ) -> Array[SemanticDiagnostic] raise OracleError
}

///|
/// Tier 2 type-conservation guard policy.
#derive(Eq, @debug.Debug)
pub(all) struct TypeGuardConfig {
  enabled : Bool
  max_type_checks : Int32
  per_check_timeout_ms : Int32
  deny_new_warnings : Bool
  proximity_lines : Int32
}

///|
pub fn TypeGuardConfig::default() -> TypeGuardConfig {
  {
    enabled: true,
    max_type_checks: 12,
    per_check_timeout_ms: 15_000,
    deny_new_warnings: false,
    proximity_lines: 2,
  }
}
