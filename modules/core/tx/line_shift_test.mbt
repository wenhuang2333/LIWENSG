///|
fn diag(
  file : String,
  line : Int32,
  message : String,
  code : String?,
) -> @tx.SemanticDiagnostic {
  {
    file,
    start_line: line,
    start_col: 1,
    end_line: line,
    end_col: 1,
    severity: @tx.OracleSeverity::Error,
    code,
    message,
  }
}

///|
test "line projection is identity without patches" {
  assert_eq(@tx.project_old_line_to_new(7, []), 7)
}

///|
test "line projection maps inside a growing patch" {
  let patches : Array[@tx.LineShiftPatch] = [
    {
      path: "a.mbt",
      old_start_line: 10,
      old_end_line: 10,
      new_start_line: 10,
      new_end_line: 12,
    },
  ]
  assert_eq(@tx.project_old_line_to_new(9, patches), 9)
  assert_eq(@tx.project_old_line_to_new(10, patches), 10)
  assert_eq(@tx.project_old_line_to_new(11, patches), 13)
  assert_eq(@tx.project_old_line_to_new(20, patches), 22)
}

///|
test "line projection clamps stale line numbers inside a patch" {
  let patches : Array[@tx.LineShiftPatch] = [
    {
      path: "a.mbt",
      old_start_line: 3,
      old_end_line: 6,
      new_start_line: 3,
      new_end_line: 3,
    },
  ]
  assert_eq(@tx.project_old_line_to_new(4, patches), 3)
  assert_eq(@tx.project_old_line_to_new(6, patches), 3)
  assert_eq(@tx.project_old_line_to_new(7, patches), 4)
}

///|
test "diagnostic projection ignores patches for other files" {
  let patches : Array[@tx.LineShiftPatch] = [
    {
      path: "other.mbt",
      old_start_line: 1,
      old_end_line: 1,
      new_start_line: 1,
      new_end_line: 5,
    },
  ]
  // a.mbt errors must not be shifted by another file's patches.
  let baseline = [diag("a.mbt", 2, "boom", None)]
  let after = [diag("a.mbt", 6, "boom", None)]
  let fresh = @tx.diff_diagnostics_with_projection(baseline, after, patches)
  assert_eq(fresh.length(), 1)
  assert_eq(fresh[0].start_line, 6)
}

///|
test "diagnostic projection avoids false positives on shifted baseline" {
  let baseline = [diag("a.mbt", 20, "Type mismatch: Int vs String", Some("E0001"))]
  // A patch replaces 2 lines with 4 lines above line 20, shifting it by +2.
  let patches : Array[@tx.LineShiftPatch] = [
    {
      path: "a.mbt",
      old_start_line: 5,
      old_end_line: 6,
      new_start_line: 5,
      new_end_line: 8,
    },
  ]
  let after = [diag("a.mbt", 22, "Type mismatch: Int vs String", Some("E0001"))]
  let fresh = @tx.diff_diagnostics_with_projection(
    baseline,
    after,
    patches,
  )
  assert_eq(fresh.length(), 0)
}

///|
test "diagnostic projection reports genuinely new errors" {
  let baseline = [diag("a.mbt", 20, "Type mismatch", Some("E0001"))]
  let patches : Array[@tx.LineShiftPatch] = [
    {
      path: "a.mbt",
      old_start_line: 5,
      old_end_line: 5,
      new_start_line: 5,
      new_end_line: 5,
    },
  ]
  let after = [
    diag("a.mbt", 20, "Type mismatch", Some("E0001")),
    diag("a.mbt", 30, "Undefined method sub", Some("E0004")),
  ]
  let fresh = @tx.diff_diagnostics_with_projection(baseline, after, patches)
  assert_eq(fresh.length(), 1)
  assert_eq(fresh[0].start_line, 30)
  assert_eq(fresh[0].code, Some("E0004"))
}

///|
test "diagnostic projection matches duplicate baseline errors as a multiset" {
  let baseline = [
    diag("a.mbt", 4, "same", None),
    diag("a.mbt", 4, "same", None),
  ]
  let after = [
    diag("a.mbt", 4, "same", None),
    diag("a.mbt", 4, "same", None),
    diag("a.mbt", 4, "same", None),
  ]
  let fresh = @tx.diff_diagnostics_with_projection(baseline, after, [])
  assert_eq(fresh.length(), 1)
}

///|
test "warnings are ignored unless deny_new_warnings is set" {
  let warning : @tx.SemanticDiagnostic = {
    file: "a.mbt",
    start_line: 3,
    start_col: 1,
    end_line: 3,
    end_col: 1,
    severity: @tx.OracleSeverity::Warning,
    code: Some("W0001"),
    message: "unused variable",
  }
  let relaxed = @tx.diff_diagnostics_with_projection([], [warning], [])
  assert_eq(relaxed.length(), 0)
  let strict = @tx.diff_diagnostics_with_projection(
    [],
    [warning],
    [],
    deny_new_warnings=true,
  )
  assert_eq(strict.length(), 1)
}
