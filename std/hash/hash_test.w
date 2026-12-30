// The tests of std/hash: known answers from the specifications' and
// reference implementations' test vectors (the CRC check values, RFC 3720
// B.4, the SipHash paper's vectors, xxHash's sanity values), and pieces.

// The bytes 0, 1, …, 1023 (mod 256).
seq :: fn() -> [1024]u8 {
    b: [1024]u8
    for i in 0..1024 { b[i] = truncate(u8, cast(u64, i)) }
    return b
}

test "fnv1a64" {
    assert(fnv1a64("") == 0xcbf29ce484222325 && fnv1a64("a") == 0xaf63dc4c8601ec8c)
    assert(fnv1a64(cast(bytes, "foobar")) == 0x85944171f73967e8)
}

test "crc32, crc32c, adler32" {
    buf := seq()
    assert(crc32("123456789") == 0xCBF43926 && crc32("") == 0)
    assert(crc32(buf[..100]) == 0x58c932f5)
    assert(crc32c("123456789") == 0xE3069283)
    zeros: [32]u8
    ones: [32]u8
    for i in 0..32 { ones[i] = 0xFF }
    assert(crc32c(zeros[..]) == 0x8A9136AA && crc32c(ones[..]) == 0x62A8AB43 && crc32c(buf[..32]) == 0x46DD794E)
    assert(adler32("Wikipedia") == 0x11E60398 && adler32("") == 1)
}

test "checksums in pieces" {
    buf := seq()
    data := buf[..1000]
    for cut in 0..1001 {
        if cut % 97 != 0 && cut != 1000 { continue }
        assert(crc32_update(crc32(data[..cut]), data[cut..]) == crc32(data))
        assert(crc32c_update(crc32c(data[..cut]), data[cut..]) == crc32c(data))
        assert(adler32_update(adler32(data[..cut]), data[cut..]) == adler32(data))
    }
}

test "adler32 over the reduction interval" {
    big: [7680]u8
    for i in 0..len(big) { big[i] = truncate(u8, cast(u64, i)) }
    acc: u32 = 1
    for k in 0..30 { acc = adler32_update(acc, big[..256]) }
    assert(acc == 0x967df1d3 && adler32(big[..]) == acc)
}

test "xxh64" {
    buf := seq()
    assert(xxh64("", 0) == 0xEF46DB3751D8E999 && xxh64("a", 0) == 0xD24EC4F1A98C6E5B)
    assert(xxh64("abc", 0) == 0x44BC2CF5AD770999 && xxh64("", 1) == 0xD5AFBA1336A3BE4B)
    assert(xxh64(buf[..100], 0) == 0x6AC1E58032166597 && xxh64(buf[..100], 1) == 0x3D19A3A2098A7023)
}

test "siphash" {
    buf := seq()
    k0: u64 = 0x0706050403020100
    k1: u64 = 0x0F0E0D0C0B0A0908
    assert(siphash(k0, k1, buf[..0]) == 0x726fdb47dd0e0e31)
    assert(siphash(k0, k1, buf[..1]) == 0x74f839c593dc67fd)
    assert(siphash(k0, k1, buf[..7]) == 0xab0200f58b01d137)
    assert(siphash(k0, k1, buf[..8]) == 0x93f5f5799a932462)
    assert(siphash(k0, k1, buf[..15]) == 0xa129ca6149be45e5)
    assert(siphash(k0, k1, buf[..63]) == 0x958a324ceb064572)
}
