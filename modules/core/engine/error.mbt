///|
/// Layered, strongly-typed engine errors.
#derive(@debug.Debug)
pub(all) suberror SgError {
  InvalidUtf8(byte_offset~ : Int32)
  UnsupportedLanguage(String)
  ParseFailed(lang~ : @cst.LangId, detail~ : String)
  LanguageNotParseable(lang~ : @cst.LangId, scanner~ : String?)
  PatternCompileFailed(pattern~ : String, reason~ : String)
  UnknownUtilRule(String)
  CyclicUtilDependency(Array[String])
  InvalidRegex(pattern~ : String, detail~ : String)
  InvalidRuleSchema(path~ : String, detail~ : String)
  OracleFailed(oracle~ : String, detail~ : String)
}

///|
pub impl Show for SgError with fn output(self, logger) {
  match self {
    InvalidUtf8(byte_offset~) =>
      logger.write_string("invalid UTF-8 at byte " + byte_offset.to_string())
    UnsupportedLanguage(lang) =>
      logger.write_string("unsupported language: " + lang)
    ParseFailed(lang~, detail~) =>
      logger.write_string("parse failed for " + lang.name() + ": " + detail)
    LanguageNotParseable(lang~, scanner~) =>
      logger.write_string(
        "language " +
        lang.name() +
        " is not parseable (scanner " +
        scanner.unwrap_or("<none>") +
        ")",
      )
    PatternCompileFailed(pattern~, reason~) =>
      logger.write_string("pattern \"" + pattern + "\": " + reason)
    UnknownUtilRule(name) => logger.write_string("unknown util rule: " + name)
    CyclicUtilDependency(path) =>
      logger.write_string("cyclic util dependency: " + path.join(" -> "))
    InvalidRegex(pattern~, detail~) =>
      logger.write_string("invalid regex \"" + pattern + "\": " + detail)
    InvalidRuleSchema(path~, detail~) =>
      logger.write_string("invalid rule schema at " + path + ": " + detail)
    OracleFailed(oracle~, detail~) =>
      logger.write_string("oracle " + oracle + " failed: " + detail)
  }
}
