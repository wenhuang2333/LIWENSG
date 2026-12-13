///|
/// Maps UTF-16 code unit indices (the coordinate system of
/// `moonbitlang/parser/untyped_cst` `source_span`) to UTF-8 byte offsets.
///
/// A pure-ASCII source without a BOM uses the zero-allocation fast path
/// (`table` stays empty and `to_utf8(u) == u`).
pub struct Utf16ToUtf8Map {
  table : Array[Int32]
  bom_offset : Int32
  utf16_len : Int32
  byte_len : Int32
}

///|
fn is_utf8_bom(bytes : BytesView) -> Bool {
  bytes.length() >= 3 &&
  bytes[0] == b'\xEF' &&
  bytes[1] == b'\xBB' &&
  bytes[2] == b'\xBF'
}

///|
/// Detect a leading UTF-8 BOM and return its byte length (0 or 3).
pub fn utf8_bom_len(bytes : BytesView) -> Int32 {
  if is_utf8_bom(bytes) {
    3
  } else {
    0
  }
}

///|
/// Build the mapping in a single O(N) pass.
pub fn Utf16ToUtf8Map::from_utf8(bytes : BytesView) -> Utf16ToUtf8Map {
  let len = bytes.length()
  let bom = if is_utf8_bom(bytes) { 3 } else { 0 }
  let table : Array[Int32] = Array()
  let mut pos = bom
  let mut units = 0
  let mut has_non_ascii = false
  while pos < len {
    let b0 = bytes[pos].to_int()
    let nbytes = if b0 < 0x80 {
      1
    } else if b0 < 0xE0 {
      2
    } else if b0 < 0xF0 {
      3
    } else {
      4
    }
    let nunits = if nbytes == 4 { 2 } else { 1 }
    if nbytes > 1 {
      has_non_ascii = true
    }
    for _ in 0..<nunits {
      table.push(pos.to_int())
    }
    units = units + nunits
    let next = pos + nbytes
    pos = if next > len { len } else { next }
  }
  let final_table = if has_non_ascii || bom > 0 { table } else { Array() }
  {
    table: final_table,
    bom_offset: bom,
    utf16_len: units.to_int(),
    byte_len: len.to_int(),
  }
}

///|
/// Convert a UTF-16 code unit index to a UTF-8 byte offset in the *original*
/// bytes (including any BOM).
pub fn Utf16ToUtf8Map::to_utf8(self : Utf16ToUtf8Map, unit : Int32) -> Int32 {
  if unit <= 0 {
    return self.bom_offset
  }
  if self.table.is_empty() {
    let v = unit + self.bom_offset
    if v > self.byte_len {
      self.byte_len
    } else {
      v
    }
  } else if unit >= self.utf16_len {
    self.byte_len
  } else {
    self.table[unit.to_int()]
  }
}

///|
pub fn Utf16ToUtf8Map::utf16_len(self : Utf16ToUtf8Map) -> Int32 {
  self.utf16_len
}

///|
pub fn Utf16ToUtf8Map::bom_offset(self : Utf16ToUtf8Map) -> Int32 {
  self.bom_offset
}

///|
/// True when the zero-allocation ASCII path is active.
pub fn Utf16ToUtf8Map::is_ascii_fast_path(self : Utf16ToUtf8Map) -> Bool {
  self.table.is_empty()
}
