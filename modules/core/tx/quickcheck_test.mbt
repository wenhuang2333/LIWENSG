// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// ---------------------------------------------------------------------------
// Property 5 — `ReverseByteHunk` bit-exact reversibility identity.
//
// For every generated `(before, after)` byte pair:
//
//   apply_reverse_hunks(after, build_reverse_hunks(before, after)) == before
//
// The generator deliberately mixes empty buffers, UTF-8 BOM, CRLF/LF,
// multi-byte CJK / 4-byte emoji and single-byte insertions / deletions /
// replacements so the identity is exercised on every boundary shape.
// ---------------------------------------------------------------------------

///|
fn qc_pool(rs : @splitmix.RandomState) -> String {
  let fragments : Array[String] = [
    "alpha", "beta", "x = 1;", "中文注释", "🚀", "🦀", "🐇", "\r\n", "\n",
    "  ", "///|", "let y = 42", "é", "e\u{301}",
  ]
  let count = rs.next_uint(limit=8U).reinterpret_as_int()
  let builder = StringBuilder()
  for _ in 0..<count {
    let index = rs
      .next_uint(limit=fragments.length().reinterpret_as_uint())
      .reinterpret_as_int()
    builder.write_string(fragments[index])
  }
  builder.to_string()
}

///|
fn qc_make_before(rs : @splitmix.RandomState) -> Bytes {
  let body = @utf8.encode(qc_pool(rs))
  if rs.next_uint(limit=4U) == 0U {
    // Prefix a UTF-8 BOM on roughly a quarter of samples.
    let with_bom = @buffer.Buffer::Buffer(capacity=body.length() + 3)
    with_bom.write_byte(b'\xEF')
    with_bom.write_byte(b'\xBB')
    with_bom.write_byte(b'\xBF')
    with_bom.write_bytesview(body[:])
    with_bom.to_bytes()
  } else {
    body
  }
}

///|
fn qc_random_byte(rs : @splitmix.RandomState) -> Byte {
  // Keep mutations mostly printable ASCII but allow any byte value.
  let roll = rs.next_uint(limit=8U)
  if roll < 6U {
    let alphabet : Array[Byte] = [
      b'a', b'Z', b'0', b' ', b'\n', b'\r', b'-', b'_', b'{', b'}', b';',
    ]
    alphabet[rs
    .next_uint(limit=alphabet.length().reinterpret_as_uint())
    .reinterpret_as_int()]
  } else {
    rs.next_uint(limit=256U).to_byte()
  }
}

///|
fn qc_mutate(rs : @splitmix.RandomState, input : Bytes) -> Bytes {
  let bytes = input.to_array()
  let ops = rs.next_uint(limit=3U).reinterpret_as_int()
  for _ in 0..<ops {
    let len = bytes.length()
    let variant = rs.next_uint(limit=3U)
    let pos = if len == 0 {
      0
    } else {
      rs.next_uint(limit=len.reinterpret_as_uint()).reinterpret_as_int()
    }
    if variant == 0U {
      // Insertion of one or more bytes.
      let n = rs.next_uint(limit=4U).reinterpret_as_int() + 1
      for offset in 0..<n {
        bytes.insert(pos + offset, qc_random_byte(rs))
      }
    } else if variant == 1U {
      // Deletion of a small region.
      if len > 0 {
        let n = rs.next_uint(limit=4U).reinterpret_as_int() + 1
        let take = if pos + n > len { len - pos } else { n }
        for _ in 0..<take {
          if bytes.length() > 0 {
            ignore(bytes.remove(pos))
          }
        }
      }
      // In-place replacement of a small region.
    } else if len > 0 {
      let n = rs.next_uint(limit=4U).reinterpret_as_int() + 1
      let take = if pos + n > len { len - pos } else { n }
      for offset in 0..<take {
        if pos + offset < bytes.length() {
          bytes.set(pos + offset, qc_random_byte(rs))
        }
      }
    }
  }
  Bytes::from_array(bytes)
}

///|
fn qc_reverse_roundtrip(seed : UInt64) -> Bool {
  let rs = @splitmix.RandomState::RandomState(seed~)
  let before = qc_make_before(rs)
  let after = qc_mutate(rs, before)
  let hunks = @tx.build_reverse_hunks(before, after)
  let restored = @tx.apply_reverse_hunks(after, hunks) catch {
    _ => return false
  }
  restored == before
}

///|
test "quickcheck property 5: reverse hunks restore the original bytes exactly" {
  @quickcheck.check(
    (seed : UInt64) => qc_reverse_roundtrip(seed),
    count=200,
    max_size=100,
    seed=0x5EED_0005UL,
    counterexample_context=fn(seed) { "seed=" + seed.to_string() },
  )
}

///|
test "reverse hunks round-trip fixed edge shapes" {
  let cases : Array[(Bytes, Bytes)] = [
    (b"", b""),
    (b"", b"added\n"),
    (b"removed\n", b""),
    (b"\xEF\xBB\xBFa\r\nb\n", b"\xEF\xBB\xBFa\nb\n"),
    (@utf8.encode("中文🚀\r\n"), @utf8.encode("中文🦀\r\n")),
    (b"one two", b"one 2"),
  ]
  for pair in cases {
    let (before, after) = pair
    let restored = @tx.apply_reverse_hunks(
      after,
      @tx.build_reverse_hunks(before, after),
    ) catch {
      _ => abort("reverse hunks failed")
    }
    assert_eq(restored, before)
  }
}
