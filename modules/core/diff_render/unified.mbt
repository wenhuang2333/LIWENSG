///|
/// Split a string into line tokens that retain their terminator. Every byte of
/// the input belongs to exactly one token; an empty input yields no tokens.
fn split_line_tokens(text : String) -> Array[String] {
  let out : Array[String] = Array()
  if text.length() == 0 {
    return out
  }
  let mut start = 0
  let n = text.length()
  let mut i = 0
  while i < n {
    if text.get_char(i).unwrap() == '\n' {
      out.push(text[start:i + 1].to_owned())
      start = i + 1
    }
    i = i + 1
  }
  if start < n {
    out.push(text[start:n].to_owned())
  }
  out
}

///|
fn emit_prefixed_lines(
  buf : StringBuilder,
  prefix : String,
  view : ArrayView[String],
  start : Int32,
  len : Int32,
) -> Unit {
  let mut k = 0
  while k < len {
    let line = view[(start + k).to_int()]
    buf.write_string(prefix)
    buf.write_string(line)
    if !line.has_suffix("\n") {
      buf.write_string("\n")
    }
    k = k + 1
  }
}

///|
fn render_hunk(buf : StringBuilder, hunk : @diff.Hunk[String]) -> Unit {
  buf.write_string(hunk.header())
  buf.write_string("\n")
  let old_view = hunk.old_view()
  let new_view = hunk.new_view()
  for edit in hunk.edits() {
    match edit {
      @diff.Delete(old_index~, old_len~, ..) =>
        emit_prefixed_lines(buf, "-", old_view, old_index, old_len)
      @diff.Insert(new_index~, new_len~, ..) =>
        emit_prefixed_lines(buf, "+", new_view, new_index, new_len)
      @diff.Equal(old_index~, len~, ..) =>
        emit_prefixed_lines(buf, " ", old_view, old_index, len)
    }
  }
}

///|
/// Render a Git-compatible unified diff with Patience alignment.
///
/// Returns the empty string when the two texts are byte-for-byte equal.
pub fn render_unified_diff(
  path : String,
  old_source : String,
  new_source : String,
  context? : Int32 = 3,
) -> String {
  if old_source == new_source {
    return ""
  }
  let old_lines = split_line_tokens(old_source)
  let new_lines = split_line_tokens(new_source)
  let diff = @diff.Diff::Diff(
    old=old_lines[:],
    new=new_lines[:],
    algorithm=@diff.DiffAlgorithm::Patience,
  )
  let hunks = diff.group(context=context)
  if hunks.is_empty() {
    return ""
  }
  let buf = StringBuilder()
  buf.write_string("--- a/")
  buf.write_string(path)
  buf.write_string("\n+++ b/")
  buf.write_string(path)
  buf.write_string("\n")
  for hunk in hunks {
    render_hunk(buf, hunk)
  }
  buf.to_string()
}

///|
/// Render the reverse of a unified diff (`new` -> `old`), useful for audit.
pub fn render_reverse_unified_diff(
  path : String,
  old_source : String,
  new_source : String,
  context? : Int32 = 3,
) -> String {
  render_unified_diff(path, new_source, old_source, context=context)
}

///|
const ANSI_RESET : String = "\u{1b}[0m"

///|
const ANSI_RED : String = "\u{1b}[31m"

///|
const ANSI_GREEN : String = "\u{1b}[32m"

///|
const ANSI_CYAN : String = "\u{1b}[36m"

///|
const ANSI_BOLD : String = "\u{1b}[1m"

///|
fn ansi_color_for(line : String) -> String? {
  if line.has_prefix("+++") || line.has_prefix("---") || line.has_prefix("diff ") {
    return Some(ANSI_BOLD)
  }
  if line.has_prefix("@@") {
    return Some(ANSI_CYAN)
  }
  if line.has_prefix("+") {
    return Some(ANSI_GREEN)
  }
  if line.has_prefix("-") {
    return Some(ANSI_RED)
  }
  None
}

///|
/// Colorize the lines of a unified diff for terminal display.
pub fn render_ansi_diff(unified_diff : String) -> String {
  let buf = StringBuilder()
  for token in split_line_tokens(unified_diff) {
    let has_newline = token.has_suffix("\n")
    let line = if has_newline {
      token[:token.length() - 1].to_owned()
    } else {
      token
    }
    match ansi_color_for(line) {
      Some(color) => {
        buf.write_string(color)
        buf.write_string(line)
        buf.write_string(ANSI_RESET)
      }
      None => buf.write_string(line)
    }
    if has_newline {
      buf.write_string("\n")
    }
  }
  buf.to_string()
}
