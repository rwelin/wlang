// The examples of std/hash, shown in its reference (std/STYLE.md §11).
hash :: import "std/hash"

test "example: hash" {
    assert(hash.crc32("123456789") == 0xCBF43926)
    assert(hash.xxh64("abc", 0) == 0x44BC2CF5AD770999)
    assert(hash.fnv1a64(cast(bytes, "a")) == 0xaf63dc4c8601ec8c)
}

test "example: hash.crc32_update" {
    // the CRC of a stream, piece by piece
    crc: u32 = 0
    crc = hash.crc32_update(crc, "12345")
    crc = hash.crc32_update(crc, "6789")
    assert(crc == hash.crc32("123456789"))
}

test "example: hash.siphash" {
    // a secret key (from a random source in a real program)
    k0: u64 = 0x0706050403020100
    k1: u64 = 0x0F0E0D0C0B0A0908
    assert(hash.siphash(k0, k1, "") == 0x726fdb47dd0e0e31)
}
