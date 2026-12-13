///|
/// The rendered replacement's slot provenance, in character offsets of the
/// un-indented rendering. `w_src` is the leading whitespace width of the
/// captured text's first source line (0 for mid-line captures).
pub(all) struct SlotOrigin {
  start : Int32
  end : Int32
  w_src : Int32
}

///|
fn is_horizontal_space(c : Char) -> Bool {
  c == ' ' || c == '\t'
}

///|
/// The leading whitespace of the source line containing `byte_offset`.
pub fn line_indent_string(
  source : Bytes,
  byte_offset : Int32,
  line_index : @cst.LineIndex,
) -> String {
  let (line, _) = line_index.byte_to_utf16_pos(byte_offset)
  let span = line_index.line_to_byte_span(line)
  let start = span.start.to_int()
  let limit = source.length()
  let mut i = start
  while i < limit && (source[i] == b' ' || source[i] == b'\t') {
    i = i + 1
  }
  @utf8.decode_lossy(source[start:i])
}

///|
/// Leading whitespace width between the start of the line and the capture.
/// Returns 0 when the capture starts mid-line after non-whitespace content.
pub fn capture_start_indent_width(
  source : Bytes,
  byte_offset : Int32,
  line_index : @cst.LineIndex,
) -> Int32 {
  let (line, _) = line_index.byte_to_utf16_pos(byte_offset)
  let span = line_index.line_to_byte_span(line)
  let start = span.start.to_int()
  let stop = byte_offset.to_int()
  let mut i = start
  while i < stop && (source[i] == b' ' || source[i] == b'\t') {
    i = i + 1
  }
  if i == stop {
    stop - start
  } else {
    0
  }
}

///|
pub fn eol_text(eol : @cst.LineEnding) -> String {
  match eol {
    @cst.LineEnding::CrLf => "\r\n"
    @cst.LineEnding::Lf => "\n"
  }
}

///|
fn all_horizontal_space(chars : Array[Char], start : Int, stop : Int) -> Bool {
  let mut i = start
  while i < stop {
    if !is_horizontal_space(chars[i]) {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Re-indent a rendered replacement: shift every continuation line by the
/// target line's baseline indentation, strip a capture's original common
/// indentation, never emit trailing spaces on blank lines, and normalize all
/// line endings to the source's dominant style.
pub fn reindent_replacement(
  raw : String,
  origins : Array[SlotOrigin],
  base_indent : String,
  eol : @cst.LineEnding,
) -> String {
  if raw == "" {
    return raw
  }
  let chars = raw.to_array()
  let n = chars.length()
  let out = StringBuilder()
  let eol_string = eol_text(eol)
  let mut line_start = 0
  let mut line_index = 0
  let mut i = 0
  while i <= n {
    if i == n || chars[i] == '\n' {
      let mut stop = i
      if stop > line_start && chars[stop - 1] == '\r' {
        stop = stop - 1
      }
      if line_index == 0 {
        out.write_string(String::from_array(chars[line_start:stop]))
      } else if all_horizontal_space(chars, line_start, stop) {
        // Blank line: emit nothing (no trailing whitespace).
      } else {
        let mut whitespace = 0
        while line_start + whitespace < stop &&
          is_horizontal_space(chars[line_start + whitespace]) {
          whitespace = whitespace + 1
        }
        let mut strip = 0
        for origin in origins {
          let origin_start = origin.start.to_int()
          if origin_start <= line_start && line_start < origin.end.to_int() {
            let available = origin.w_src.to_int()
            strip = if whitespace < available { whitespace } else { available }
            break
          }
        }
        out.write_string(base_indent)
        out.write_string(
          String::from_array(chars[line_start + strip:stop]),
        )
      }
      if i < n {
        out.write_string(eol_string)
      }
      line_start = i + 1
      line_index = line_index + 1
    }
    i = i + 1
  }
  out.to_string()
}
