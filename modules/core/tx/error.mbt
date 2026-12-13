///|
/// Transaction, certificate and reverse-patch failures.
#derive(@debug.Debug)
pub(all) suberror TxError {
  TxNotFoundOrExpired(String)
  StaleFileConflict(paths~ : Array[String])
  UnacknowledgedRejections(count~ : Int32)
  HashMismatchOnRollback(path~ : String, expected~ : String, actual~ : String)
  SandboxViolation(path~ : String)
  IoFailed(path~ : String, detail~ : String)
  InvalidCertificate(String)
}

///|
pub impl Show for TxError with fn output(self, logger) {
  match self {
    TxNotFoundOrExpired(id) =>
      logger.write_string("transaction not found or expired: " + id)
    StaleFileConflict(paths~) =>
      logger.write_string("stale file conflict: " + paths.join(", "))
    UnacknowledgedRejections(count~) =>
      logger.write_string(
        count.to_string() + " unacknowledged rejected edit(s)",
      )
    HashMismatchOnRollback(path~, expected~, actual~) =>
      logger.write_string(
        "hash mismatch on rollback for " +
        path +
        ": expected " +
        expected +
        ", actual " +
        actual,
      )
    SandboxViolation(path~) => logger.write_string("sandbox violation: " + path)
    IoFailed(path~, detail~) =>
      logger.write_string("I/O failed for " + path + ": " + detail)
    InvalidCertificate(detail) =>
      logger.write_string("invalid certificate: " + detail)
  }
}
