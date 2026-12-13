///|
/// The dominant line terminator of a source file.
#derive(Eq, @debug.Debug)
pub(all) enum LineEnding {
  Lf
  CrLf
}

///|
/// Byte-offset line index built lazily by `CstTree`.
///
/// Serves three coordinate systems at once: Tree-sitter points (0-based row,
/// UTF-8 byte column), SARIF/LSP positions (1-based line, 1-based UTF-16
/// column) and line-number -> byte-span projection for Tier 2 diagnostics.
pub struct LineIndex {
  source : Bytes
  line_starts : Array[Int32]
  eol : LineEnding
  source_len : Int32
}

///|
pub fn LineIndex::from_bytes(source : Bytes) -> LineIndex {
  let bytes = source[:]
  let starts : Array[Int32] = Array()
  starts.push(0)
  let len = bytes.length()
  let mut crlf = 0
  let mut lf = 0
  for i in 0..<len {
    if bytes[i] == b'\n' {
      if i > 0 && bytes[i - 1] == b'\r' {
        crlf = crlf + 1
      } else {
        lf = lf + 1
      }
      starts.push((i + 1).to_int())
    }
  }
  {
    source,
    line_starts: starts,
    eol: if crlf > lf {
      LineEnding::CrLf
    } else {
      LineEnding::Lf
    },
    source_len: len.to_int(),
  }
}

///|
pub fn LineIndex::line_count(self : LineIndex) -> Int32 {
  self.line_starts.length().to_int()
}

///|
pub fn LineIndex::line_ending(self : LineIndex) -> LineEnding {
  self.eol
}

///|
/// Index of the line containing `byte` (0-based).
fn LineIndex::row_of(self : LineIndex, byte : Int32) -> Int32 {
  let starts = self.line_starts
  let mut lo = 0
  let mut hi = starts.length() - 1
  while lo < hi {
    let mid = (lo + hi + 1) / 2
    if starts[mid] <= byte {
      lo = mid
    } else {
      hi = mid - 1
    }
  }
  lo
}

///|
/// 0-based `(row, UTF-8 byte column)` directly matching Tree-sitter `Point`.
pub fn LineIndex::byte_to_ts_point(
  self : LineIndex,
  byte_offset : Int32,
) -> (Int32, Int32) {
  let b = if byte_offset < 0 {
    0
  } else if byte_offset > self.source_len {
    self.source_len
  } else {
    byte_offset
  }
  let row = self.row_of(b)
  (row.to_int(), b - self.line_starts[row])
}

///|
/// Count UTF-16 code units in `bytes[start..stop)`.
fn utf16_units_in(bytes : BytesView, start : Int32, stop : Int32) -> Int32 {
  let mut units = 0
  let mut i = start
  while i < stop && i < bytes.length() {
    let b0 = bytes[i].to_int()
    if b0 < 0x80 {
      i = i + 1
      units = units + 1
    } else if b0 < 0xE0 {
      i = i + 2
      units = units + 1
    } else if b0 < 0xF0 {
      i = i + 3
      units = units + 1
    } else {
      i = i + 4
      units = units + 2
    }
  }
  units
}

///|
/// 1-based `(line, UTF-16 column)` matching SARIF 2.1.0 / LSP.
pub fn LineIndex::byte_to_utf16_pos(
  self : LineIndex,
  byte_offset : Int32,
) -> (Int32, Int32) {
  let b = if byte_offset < 0 {
    0
  } else if byte_offset > self.source_len {
    self.source_len
  } else {
    byte_offset
  }
  let row = self.row_of(b)
  let start = self.line_starts[row]
  let units = utf16_units_in(self.source[:], start.to_int(), b.to_int())
  (row.to_int() + 1, units + 1)
}

///|
/// The exact byte interval of a 1-based line, excluding its line terminator.
pub fn LineIndex::line_to_byte_span(
  self : LineIndex,
  line_1based : Int32,
) -> ByteSpan {
  let n = self.line_starts.length()
  if n == 0 {
    return { start: 0, end: 0, }
  }
  let idx = if line_1based < 1 {
    0
  } else if line_1based.to_int() > n {
    n - 1
  } else {
    line_1based.to_int() - 1
  }
  let start = self.line_starts[idx]
  let raw_end = if idx + 1 < n {
    self.line_starts[idx + 1]
  } else {
    self.source_len
  }
  let mut end = raw_end
  let bytes = self.source[:]
  if end > start && end <= self.source_len {
    if bytes[end - 1] == b'\n' {
      end = end - 1
      if end > start && bytes[end - 1] == b'\r' {
        end = end - 1
      }
    }
  }
  { start, end, }
}

///|
/// Advance a Tree-sitter point across a replacement chunk.
pub fn advance_ts_point(
  start : (Int32, Int32),
  chunk : BytesView,
) -> (Int32, Int32) {
  let (row0, col0) = start
  let mut row = row0
  let mut col = col0
  for i in 0..<chunk.length() {
    if chunk[i] == b'\n' {
      row = row + 1
      col = 0
    } else {
      col = col + 1
    }
  }
  (row, col)
}
