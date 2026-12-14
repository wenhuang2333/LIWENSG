///|
/// Coverage for the `Show` impl of every `TxError` variant.
test "coverage: TxError Show for every variant" {
  let errors : Array[@tx.TxError] = [
    @tx.TxError::TxNotFoundOrExpired("tx-42"),
    @tx.TxError::StaleFileConflict(paths=["a.mbt", "b.mbt"]),
    @tx.TxError::UnacknowledgedRejections(count=3),
    @tx.TxError::HashMismatchOnRollback(
      path="a.mbt",
      expected="aaa",
      actual="bbb",
    ),
    @tx.TxError::SandboxViolation(path="../escape.mbt"),
    @tx.TxError::IoFailed(path="a.mbt", detail="permission denied"),
    @tx.TxError::InvalidCertificate("bad signature"),
  ]
  let rendered : Array[String] = errors.map(fn(e) { Show::to_string(e) })
  assert_eq(rendered[0], "transaction not found or expired: tx-42")
  assert_eq(rendered[1], "stale file conflict: a.mbt, b.mbt")
  assert_eq(rendered[2], "3 unacknowledged rejected edit(s)")
  assert_eq(
    rendered[3],
    "hash mismatch on rollback for a.mbt: expected aaa, actual bbb",
  )
  assert_eq(rendered[4], "sandbox violation: ../escape.mbt")
  assert_eq(rendered[5], "I/O failed for a.mbt: permission denied")
  assert_eq(rendered[6], "invalid certificate: bad signature")
}
