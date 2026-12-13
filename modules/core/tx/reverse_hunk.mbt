///|
/// Standard Base64 alphabet (RFC 4648).
const B64_ALPHABET : String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

///|
fn b64_char_value(c : Char) -> Int32 {
  if c >= 'A' && c <= 'Z' {
    return c.to_int() - 'A'.to_int()
  }
  if c >= 'a' && c <= 'z' {
    return c.to_int() - 'a'.to_int() + 26
  }
  if c >= '0' && c <= '9' {
    return c.to_int() - '0'.to_int() + 52
  }
  if c == '+' {
    return 62
  }
  if c == '/' {
    return 63
  }
  -1
}

///|
/// Zero-dependency Base64 encoding.
pub fn base64_encode(data : BytesView) -> String {
  let buf = StringBuilder()
  let n = data.length()
  let mut i = 0
  while i + 2 < n {
    let b0 = data[i].to_int()
    let b1 = data[i + 1].to_int()
    let b2 = data[i + 2].to_int()
    let triple = (b0 << 16) | (b1 << 8) | b2
    buf.write_char(B64_ALPHABET.get_char((triple >> 18) & 63).unwrap())
    buf.write_char(B64_ALPHABET.get_char((triple >> 12) & 63).unwrap())
    buf.write_char(B64_ALPHABET.get_char((triple >> 6) & 63).unwrap())
    buf.write_char(B64_ALPHABET.get_char(triple & 63).unwrap())
    i = i + 3
  }
  let remaining = n - i
  if remaining == 1 {
    let b0 = data[i].to_int()
    let triple = b0 << 16
    buf.write_char(B64_ALPHABET.get_char((triple >> 18) & 63).unwrap())
    buf.write_char(B64_ALPHABET.get_char((triple >> 12) & 63).unwrap())
    buf.write_string("==")
  } else if remaining == 2 {
    let b0 = data[i].to_int()
    let b1 = data[i + 1].to_int()
    let triple = (b0 << 16) | (b1 << 8)
    buf.write_char(B64_ALPHABET.get_char((triple >> 18) & 63).unwrap())
    buf.write_char(B64_ALPHABET.get_char((triple >> 12) & 63).unwrap())
    buf.write_char(B64_ALPHABET.get_char((triple >> 6) & 63).unwrap())
    buf.write_string("=")
  }
  buf.to_string()
}

///|
/// Zero-dependency Base64 decoding. Returns `None` on malformed input.
pub fn base64_decode(text : StringView) -> Bytes? {
  let values : Array[Int32] = Array()
  let n = text.length()
  let mut i = 0
  let mut padding = 0
  while i < n {
    let c = text.get_char(i).unwrap()
    if c == '=' {
      padding = padding + 1
    } else {
      let v = b64_char_value(c)
      if v < 0 {
        return None
      }
      values.push(v)
    }
    i = i + 1
  }
  let out : Array[Byte] = Array()
  let total = values.length()
  let mut j = 0
  while j + 3 < total {
    let triple = (values[j] << 18) |
      (values[j + 1] << 12) |
      (values[j + 2] << 6) |
      values[j + 3]
    out.push(((triple >> 16) & 0xFF).to_byte())
    out.push(((triple >> 8) & 0xFF).to_byte())
    out.push((triple & 0xFF).to_byte())
    j = j + 4
  }
  let remainder = total - j
  if remainder == 2 {
    let triple = (values[j] << 18) | (values[j + 1] << 12)
    out.push(((triple >> 16) & 0xFF).to_byte())
  } else if remainder == 3 {
    let triple = (values[j] << 18) |
      (values[j + 1] << 12) |
      (values[j + 2] << 6)
    out.push(((triple >> 16) & 0xFF).to_byte())
    out.push(((triple >> 8) & 0xFF).to_byte())
  } else if remainder == 1 {
    // A single leftover sextet cannot encode a byte.
    return None
  }
  let _ = padding
  Some(Bytes::from_array(out[:]))
}

///|
/// A compact, deterministic reverse byte replacement expressed in the *new*
/// file coordinate system.
pub(all) struct ReverseByteHunk {
  new_start : Int32
  new_end : Int32
  original_bytes_b64 : String
}

///|
/// One changed byte region produced by a deterministic byte-level diff.
/// `old_*` indexes the before bytes, `new_*` the after bytes.
pub(all) struct ByteEditRegion {
  old_start : Int32
  old_end : Int32
  new_start : Int32
  new_end : Int32
}

///|
/// Split bytes into line tokens (retaining terminators) and their byte offsets.
/// Tokens are Base64-encoded so distinct byte sequences never collide even for
/// malformed UTF-8.
fn line_tokens_with_starts(bytes : BytesView) -> (Array[String], Array[Int32]) {
  let tokens : Array[String] = Array()
  let starts : Array[Int32] = Array()
  starts.push(0)
  let n = bytes.length()
  let mut start = 0
  let mut i = 0
  while i < n {
    if bytes[i] == b'\n' {
      tokens.push(base64_encode(bytes[start:i + 1]))
      starts.push((i + 1).to_int())
      start = i + 1
    }
    i = i + 1
  }
  if start < n {
    tokens.push(base64_encode(bytes[start:n]))
    starts.push(n.to_int())
  }
  (tokens, starts)
}

///|
/// Deterministic byte-level diff: a sorted list of disjoint changed regions.
pub fn diff_byte_regions(
  before : Bytes,
  after : Bytes,
) -> Array[ByteEditRegion] {
  let (old_tokens, old_starts) = line_tokens_with_starts(before[:])
  let (new_tokens, new_starts) = line_tokens_with_starts(after[:])
  let out : Array[ByteEditRegion] = Array()
  if old_tokens.length() == 0 && new_tokens.length() == 0 {
    return out
  }
  let diff = @diff.Diff::Diff(
    old=old_tokens[:],
    new=new_tokens[:],
    algorithm=@diff.DiffAlgorithm::Patience,
  )
  let edits = diff.edits()
  let edit_count = edits.length()
  let mut i = 0
  while i < edit_count {
    match edits[i] {
      @diff.Equal(..) => i = i + 1
      _ => {
        let mut old_lo : Int32 = -1
        let mut old_hi : Int32 = -1
        let mut new_lo : Int32 = -1
        let mut new_hi : Int32 = -1
        let mut old_ins : Int32 = 0
        let mut new_ins : Int32 = 0
        while i < edit_count {
          match edits[i] {
            @diff.Equal(..) => break
            @diff.Delete(old_index~, old_len~, new_index~) => {
              if old_lo < 0 || old_index < old_lo {
                old_lo = old_index
              }
              if old_index + old_len > old_hi {
                old_hi = old_index + old_len
              }
              new_ins = new_index
            }
            @diff.Insert(old_index~, new_index~, new_len~) => {
              new_ins = new_index
              if new_lo < 0 || new_index < new_lo {
                new_lo = new_index
              }
              if new_index + new_len > new_hi {
                new_hi = new_index + new_len
              }
              old_ins = old_index
            }
          }
          i = i + 1
        }
        if old_lo < 0 {
          old_lo = old_ins
          old_hi = old_ins
        }
        if new_lo < 0 {
          new_lo = new_ins
          new_hi = new_ins
        }
        let old_start = old_starts[old_lo.to_int()]
        let old_end = old_starts[old_hi.to_int()]
        let new_start = new_starts[new_lo.to_int()]
        let new_end = new_starts[new_hi.to_int()]
        if old_start != old_end || new_start != new_end {
          out.push({ old_start, old_end, new_start, new_end, })
        }
      }
    }
  }
  out
}

///|
/// Build the minimal reverse hunks that restore `before` from `after`.
pub fn build_reverse_hunks(
  before : Bytes,
  after : Bytes,
) -> Array[ReverseByteHunk] {
  let regions = diff_byte_regions(before, after)
  let out : Array[ReverseByteHunk] = Array()
  for region in regions {
    let original = before[region.old_start.to_int():region.old_end.to_int()]
    out.push({
      new_start: region.new_start,
      new_end: region.new_end,
      original_bytes_b64: base64_encode(original),
    })
  }
  out
}

///|
/// Apply reverse hunks to `after`, restoring the exact original byte stream.
pub fn apply_reverse_hunks(
  after : Bytes,
  hunks : Array[ReverseByteHunk],
) -> Bytes raise TxError {
  let buffer = @buffer.Buffer::Buffer(capacity=after.length())
  let mut cursor : Int32 = 0
  let total = after.length()
  for hunk in hunks {
    if hunk.new_start < cursor {
      raise TxError::InvalidCertificate("overlapping reverse hunks")
    }
    if hunk.new_start < 0 ||
      hunk.new_end < hunk.new_start ||
      hunk.new_end > total {
      raise TxError::InvalidCertificate("reverse hunk out of bounds")
    }
    if cursor < hunk.new_start {
      buffer.write_bytesview(after[cursor.to_int():hunk.new_start.to_int()])
    }
    match base64_decode(hunk.original_bytes_b64[:]) {
      Some(original) => buffer.write_bytesview(original[:])
      None =>
        raise TxError::InvalidCertificate("malformed base64 in reverse hunk")
    }
    cursor = hunk.new_end
  }
  if cursor < total {
    buffer.write_bytesview(after[cursor.to_int():total.to_int()])
  }
  buffer.to_bytes()
}
