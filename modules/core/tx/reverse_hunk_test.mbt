///|
fn assert_same_bytes(a : Bytes, b : Bytes) -> Unit raise {
  assert_eq(a.to_array(), b.to_array())
}

///|
test "base64 roundtrip for every byte value" {
  let data : Array[Byte] = Array()
  for i = 0; i < 256; i = i + 1 {
    data.push(i.to_byte())
  }
  let bytes = Bytes::from_array(data)
  let encoded = @tx.base64_encode(bytes[:])
  match @tx.base64_decode(encoded[:]) {
    Some(decoded) => assert_same_bytes(bytes, decoded)
    None => abort("base64 decode failed")
  }
}

///|
test "base64 roundtrip for empty and short inputs" {
  assert_eq(@tx.base64_encode(b""[:]), "")
  for text in ["a", "ab", "abc", "abcd", "hello world"] {
    let bytes = @utf8.encode(text)
    let out = match @tx.base64_decode(@tx.base64_encode(bytes[:])[:]) {
      Some(value) => value
      None => abort("decode failed")
    }
    assert_same_bytes(bytes, out)
  }
}

///|
test "base64 decode rejects malformed input" {
  assert_true(@tx.base64_decode("!!!!"[:]) is None)
  assert_true(@tx.base64_decode("a"[:]) is None)
}

///|
test "reverse hunks restore BOM CRLF Chinese and emoji exactly" {
  let before = @utf8.encode(
    "\u{FEFF}# 标题\r\nfn main {\r\n  println(\"😀\")\r\n}\r\n",
  )
  let after = @utf8.encode(
    "\u{FEFF}# 标题\r\nfn main {\r\n  println(\"😀😀\")\r\n  extra()\r\n}\r\n",
  )
  let hunks = @tx.build_reverse_hunks(before, after)
  let restored = @tx.apply_reverse_hunks(after, hunks) catch {
    _ => abort("reverse apply failed")
  }
  assert_same_bytes(before, restored)
}

///|
test "reverse hunks restore multi-round edits" {
  let v0 = @utf8.encode("alpha\nbeta\ngamma\ndelta\n")
  let v1 = @utf8.encode("alpha\nBETA\ngamma\ndelta\n")
  let v2 = @utf8.encode("alpha\nBETA\ngamma\nDELTA\nomega\n")
  let h01 = @tx.build_reverse_hunks(v0, v1)
  let h12 = @tx.build_reverse_hunks(v1, v2)
  let back1 = @tx.apply_reverse_hunks(v2, h12) catch {
    _ => abort("apply failed")
  }
  assert_same_bytes(v1, back1)
  let back0 = @tx.apply_reverse_hunks(back1, h01) catch {
    _ => abort("apply failed")
  }
  assert_same_bytes(v0, back0)
}

///|
test "reverse hunks handle insertion at start and deletion at end" {
  let before = @utf8.encode("keep\nmiddle\ntail\n")
  let after = @utf8.encode("added\nkeep\nmiddle\n")
  let hunks = @tx.build_reverse_hunks(before, after)
  let restored = @tx.apply_reverse_hunks(after, hunks) catch {
    _ => abort("apply failed")
  }
  assert_same_bytes(before, restored)
}

///|
test "reverse hunks are empty for identical bytes" {
  let text = @utf8.encode("same\n")
  let hunks = @tx.build_reverse_hunks(text, text)
  assert_eq(hunks.length(), 0)
  let restored = @tx.apply_reverse_hunks(text, hunks) catch {
    _ => abort("apply failed")
  }
  assert_same_bytes(text, restored)
}

///|
test "reverse hunks handle empty files" {
  let empty : Bytes = b""
  let text = @utf8.encode("content\n")
  let forward = @tx.build_reverse_hunks(empty, text)
  let restored = @tx.apply_reverse_hunks(text, forward) catch {
    _ => abort("apply failed")
  }
  assert_same_bytes(empty, restored)
  let backward = @tx.build_reverse_hunks(text, empty)
  let restored2 = @tx.apply_reverse_hunks(empty, backward) catch {
    _ => abort("apply failed")
  }
  assert_same_bytes(text, restored2)
}

///|
test "reverse hunks reject out of bounds and malformed base64" {
  let bad : Array[@tx.ReverseByteHunk] = [
    { new_start: 10, new_end: 20, original_bytes_b64: "AAAA", },
  ]
  let rejected = try {
    let _ = @tx.apply_reverse_hunks(b"short"[:].to_owned(), bad)
    false
  } catch {
    @tx.TxError::InvalidCertificate(_) => true
    _ => false
  }
  assert_true(rejected)
  let malformed : Array[@tx.ReverseByteHunk] = [
    { new_start: 0, new_end: 0, original_bytes_b64: "!!!", },
  ]
  let rejected2 = try {
    let _ = @tx.apply_reverse_hunks(b"x"[:].to_owned(), malformed)
    false
  } catch {
    @tx.TxError::InvalidCertificate(_) => true
    _ => false
  }
  assert_true(rejected2)
}

///|
test "diff byte regions track replaced ranges" {
  let before = @utf8.encode("aaa\nbbb\nccc\n")
  let after = @utf8.encode("aaa\nBBB\nccc\n")
  let regions = @tx.diff_byte_regions(before, after)
  assert_eq(regions.length(), 1)
  assert_eq(regions[0].old_start, 4)
  assert_eq(regions[0].old_end, 8)
  assert_eq(regions[0].new_start, 4)
  assert_eq(regions[0].new_end, 8)
}
