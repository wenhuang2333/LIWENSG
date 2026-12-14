///|
/// Coverage for the `Show` impl of every `SgError` variant.
test "coverage: SgError Show for every variant" {
  let errors : Array[@engine.SgError] = [
    @engine.SgError::InvalidUtf8(byte_offset=7),
    @engine.SgError::UnsupportedLanguage("cobol"),
    @engine.SgError::ParseFailed(lang=@cst.LangId::MoonBit, detail="boom"),
    @engine.SgError::LanguageNotParseable(
      lang=@cst.LangId::MoonBit,
      scanner=Some("indent"),
    ),
    @engine.SgError::LanguageNotParseable(
      lang=@cst.LangId::Custom("cobol"),
      scanner=None,
    ),
    @engine.SgError::PatternCompileFailed(pattern="$A", reason="bad expando"),
    @engine.SgError::UnknownUtilRule("isLiteral"),
    @engine.SgError::CyclicUtilDependency(["u1", "u2", "u1"]),
    @engine.SgError::InvalidRegex(pattern="(unclosed", detail="unexpected eof"),
    @engine.SgError::InvalidRuleSchema(path="rule.inside", detail="bad kind"),
    @engine.SgError::OracleFailed(oracle="mooncheck", detail="timeout"),
  ]
  let rendered : Array[String] = errors.map(fn(e) { Show::to_string(e) })
  assert_eq(rendered[0], "invalid UTF-8 at byte 7")
  assert_eq(rendered[1], "unsupported language: cobol")
  assert_eq(rendered[2], "parse failed for moonbit: boom")
  assert_eq(rendered[3], "language moonbit is not parseable (scanner indent)")
  assert_eq(rendered[4], "language cobol is not parseable (scanner <none>)")
  assert_eq(rendered[5], "pattern \"$A\": bad expando")
  assert_eq(rendered[6], "unknown util rule: isLiteral")
  assert_eq(rendered[7], "cyclic util dependency: u1 -> u2 -> u1")
  assert_eq(rendered[8], "invalid regex \"(unclosed\": unexpected eof")
  assert_eq(rendered[9], "invalid rule schema at rule.inside: bad kind")
  assert_eq(rendered[10], "oracle mooncheck failed: timeout")
}
