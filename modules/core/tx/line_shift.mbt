///|
/// A patch expressed in both original and produced line coordinates. Lines are
/// 1-based and inclusive on both ends.
pub(all) struct LineShiftPatch {
  path : String
  old_start_line : Int32
  old_end_line : Int32
  new_start_line : Int32
  new_end_line : Int32
}

///|
fn patches_for_file(
  path : String,
  patches : Array[LineShiftPatch],
) -> Array[LineShiftPatch] {
  let out : Array[LineShiftPatch] = Array()
  for patch in patches {
    if patch.path == path {
      out.push(patch)
    }
  }
  out.sort_by(fn(a, b) {
    if a.old_start_line != b.old_start_line {
      a.old_start_line.compare(b.old_start_line)
    } else {
      a.old_end_line.compare(b.old_end_line)
    }
  })
  out
}

///|
/// Project an original (pre-edit) line number through an ordered list of
/// non-overlapping patches for the same file.
pub fn project_old_line_to_new(
  old_line : Int32,
  patches : Array[LineShiftPatch],
) -> Int32 {
  let mut delta : Int32 = 0
  for patch in patches {
    if old_line < patch.old_start_line {
      return old_line + delta
    }
    if old_line <= patch.old_end_line {
      let produced = patch.new_end_line - patch.new_start_line
      let mut offset = old_line - patch.old_start_line
      if offset > produced {
        offset = produced
      }
      return patch.new_start_line + offset
    }
    delta =
      delta +
      (patch.new_end_line - patch.new_start_line) -
      (patch.old_end_line - patch.old_start_line)
  }
  old_line + delta
}

///|
fn normalized_message(message : String) -> String {
  message.trim().to_owned()
}

///|
fn diagnostic_key(diag : SemanticDiagnostic, line : Int32) -> String {
  let code = match diag.code {
    Some(value) => value
    None => ""
  }
  diag.file +
  "|" +
  line.to_string() +
  "|" +
  code +
  "|" +
  normalized_message(diag.message)
}

///|
/// Compute the strictly new diagnostics introduced by a patch set, using
/// monotone line-shift projection of the baseline so pre-existing errors that
/// merely moved are never mistaken for new ones.
pub fn diff_diagnostics_with_projection(
  baseline : Array[SemanticDiagnostic],
  after : Array[SemanticDiagnostic],
  patches : Array[LineShiftPatch],
  deny_new_warnings? : Bool = false,
) -> Array[SemanticDiagnostic] {
  let projected : Map[String, Int32] = Map([])
  for diag in baseline {
    let file_patches = patches_for_file(diag.file, patches)
    let line = project_old_line_to_new(diag.start_line, file_patches)
    let key = diagnostic_key(diag, line)
    let count = match projected.get(key) {
      Some(value) => value
      None => 0
    }
    projected.set(key, count + 1)
  }
  let out : Array[SemanticDiagnostic] = Array()
  for diag in after {
    if diag.severity is OracleSeverity::Warning && !deny_new_warnings {
      continue
    }
    let key = diagnostic_key(diag, diag.start_line)
    match projected.get(key) {
      Some(count) =>
        if count > 1 {
          projected.set(key, count - 1)
        } else {
          let _ = projected.remove(key)
        }
      None => out.push(diag)
    }
  }
  out
}
