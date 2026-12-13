///|
test "xxh64 official vectors" {
  assert_eq(@hash.xxh64(b""[:]), 0xEF46DB3751D8E999UL)
  assert_eq(@hash.xxh64(b""[:], seed=0x9E3779B1UL), 0xAC75FDA2929B17EFUL)
  assert_eq(
    @hash.xxh64(b""[:], seed=0x9E3779B185EBCA87UL),
    0x6EC6D05F61C7E7A7UL,
  )
  assert_eq(@hash.xxh64(b"a"[:]), 0xD24EC4F1A98C6E5BUL)
  assert_eq(@hash.xxh64(b"abc"[:]), 0x44BC2CF5AD770999UL)
  assert_eq(@hash.xxh64(b"message digest"[:]), 0x066ED728FCEEB3BEUL)
  assert_eq(
    @hash.xxh64(b"abcdefghijklmnopqrstuvwxyz"[:]),
    0xCFE1F278FA89835CUL,
  )
  assert_eq(
    @hash.xxh64(b"0123456789abcdefghijklmnopqrstuvwxyz"[:]),
    0x69196C1B3AF0BFF9UL,
  )
}

///|
test "to_hex16" {
  assert_eq(@hash.to_hex16(0UL), "0000000000000000")
  assert_eq(@hash.to_hex16(0x0FUL), "000000000000000f")
  assert_eq(@hash.to_hex16(0xDEADBEEFCAFEBABEUL), "deadbeefcafebabe")
}
