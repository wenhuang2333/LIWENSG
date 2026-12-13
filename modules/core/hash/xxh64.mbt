///|
/// XXH64 round constants (xxHash specification).
pub const PRIME64_1 : UInt64 = 0x9E3779B185EBCA87UL

///|
pub const PRIME64_2 : UInt64 = 0xC2B2AE3D27D4EB4FUL

///|
pub const PRIME64_3 : UInt64 = 0x165667B19E3779F9UL

///|
pub const PRIME64_4 : UInt64 = 0x85EBCA77C2B2AE63UL

///|
pub const PRIME64_5 : UInt64 = 0x27D4EB2F165667C5UL

///|
/// Rotate a 64-bit value left by `r` bits (`0 <= r < 64`).
pub fn rotl64(x : UInt64, r : Int32) -> UInt64 {
  let rr = r & 63
  if rr == 0 {
    x
  } else {
    (x << rr) | (x >> (64 - rr))
  }
}

///|
/// The XXH64 internal round primitive.
fn round64(acc : UInt64, input : UInt64) -> UInt64 {
  rotl64(acc + input * PRIME64_2, 31) * PRIME64_1
}

///|
/// The XXH64 merge round used after the 4-lane main loop.
fn merge_round64(acc : UInt64, val : UInt64) -> UInt64 {
  let v = round64(0UL, val)
  (acc ^ v) * PRIME64_1 + PRIME64_4
}

///|
/// Final avalanche mixer. Also reused by the CST Merkle structural hash.
pub fn avalanche64(h0 : UInt64) -> UInt64 {
  let mut h = h0
  h = h ^ (h >> 33)
  h = h * PRIME64_2
  h = h ^ (h >> 29)
  h = h * PRIME64_3
  h ^ (h >> 32)
}

///|
fn read_u32_le(bytes : BytesView, pos : Int32) -> UInt64 {
  bytes[pos].to_uint64() |
  (bytes[pos + 1].to_uint64() << 8) |
  (bytes[pos + 2].to_uint64() << 16) |
  (bytes[pos + 3].to_uint64() << 24)
}

///|
fn read_u64_le(bytes : BytesView, pos : Int32) -> UInt64 {
  bytes[pos].to_uint64() |
  (bytes[pos + 1].to_uint64() << 8) |
  (bytes[pos + 2].to_uint64() << 16) |
  (bytes[pos + 3].to_uint64() << 24) |
  (bytes[pos + 4].to_uint64() << 32) |
  (bytes[pos + 5].to_uint64() << 40) |
  (bytes[pos + 6].to_uint64() << 48) |
  (bytes[pos + 7].to_uint64() << 56)
}

///|
/// Standard pure MoonBit XXH64 over a byte view.
///
/// The result is bit-identical on every backend (native / wasm / wasm-gc / js).
pub fn xxh64(bytes : BytesView, seed~ : UInt64 = 0UL) -> UInt64 {
  let len = bytes.length()
  let mut h : UInt64 = 0UL
  let mut pos = 0
  if len >= 32 {
    let mut v1 = seed + PRIME64_1 + PRIME64_2
    let mut v2 = seed + PRIME64_2
    let mut v3 = seed
    let mut v4 = seed - PRIME64_1
    while pos <= len - 32 {
      v1 = round64(v1, read_u64_le(bytes, pos))
      v2 = round64(v2, read_u64_le(bytes, pos + 8))
      v3 = round64(v3, read_u64_le(bytes, pos + 16))
      v4 = round64(v4, read_u64_le(bytes, pos + 24))
      pos = pos + 32
    }
    h = rotl64(v1, 1) + rotl64(v2, 7) + rotl64(v3, 12) + rotl64(v4, 18)
    h = merge_round64(h, v1)
    h = merge_round64(h, v2)
    h = merge_round64(h, v3)
    h = merge_round64(h, v4)
  } else {
    h = seed + PRIME64_5
  }
  h = h + len.to_uint64()
  while pos + 8 <= len {
    let k1 = round64(0UL, read_u64_le(bytes, pos))
    h = h ^ k1
    h = rotl64(h, 27) * PRIME64_1 + PRIME64_4
    pos = pos + 8
  }
  if pos + 4 <= len {
    h = h ^ (read_u32_le(bytes, pos) * PRIME64_1)
    h = rotl64(h, 23) * PRIME64_2 + PRIME64_3
    pos = pos + 4
  }
  while pos < len {
    h = h ^ (bytes[pos].to_uint64() * PRIME64_5)
    h = rotl64(h, 11) * PRIME64_1
    pos = pos + 1
  }
  avalanche64(h)
}

///|
/// Format a 64-bit value as exactly 16 lowercase hexadecimal digits.
pub fn to_hex16(val : UInt64) -> String {
  let sb = StringBuilder()
  for i in 0..<16 {
    let shift = (15 - i) * 4
    let nib = ((val >> shift) & 0xFUL).to_int()
    let code = if nib < 10 { 48 + nib } else { 87 + nib }
    sb.write_char(code.unsafe_to_char())
  }
  sb.to_string()
}
