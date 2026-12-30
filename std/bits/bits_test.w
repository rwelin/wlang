// The tests of std/bits.

test "clz and ctz" {
    assert(clz(cast(u64, 0)) == 64 && ctz(cast(u64, 0)) == 64)
    assert(clz(cast(u8, 0)) == 8 && ctz(cast(u8, 0)) == 8)
    assert(clz(cast(u32, 1)) == 31 && ctz(cast(u32, 1)) == 0)
    assert(clz(cast(u16, 0x8000)) == 0 && ctz(cast(u16, 0x8000)) == 15)
    assert(clz(cast(u64, 0x0000_0100_0000_0000)) == 23 && ctz(cast(u64, 0x0000_0100_0000_0000)) == 40)
    for i in 0..64 {
        v := cast(u64, 1) << i
        assert(clz(v) == 63 - i && ctz(v) == i && popcount(v) == 1)
        assert(clz(v | 1) == 63 - i && ctz(v | (v << 1)) == i)
    }
}

test "popcount" {
    assert(popcount(cast(u64, 0)) == 0)
    assert(popcount(~cast(u64, 0)) == 64)
    assert(popcount(cast(u8, 0xFF)) == 8)
    assert(popcount(cast(u32, 0xF0F0_0001)) == 9)
}

test "rotate" {
    assert(rotl(cast(u8, 0x81), 1) == 0x03)
    assert(rotr(cast(u8, 0x81), 1) == 0xC0)
    assert(rotl(cast(u32, 0x8000_0001), 4) == 0x0000_0018)
    assert(rotl(cast(u32, 0x1234_5678), -8) == 0x7812_3456)
    assert(rotr(cast(u32, 0x1234_5678), 8) == 0x7812_3456)
    assert(rotl(cast(u64, 1), 64) == 1 && rotl(cast(u64, 1), 65) == 2 && rotr(cast(u64, 1), 1) == 0x8000_0000_0000_0000)
    assert(rotl(cast(u16, 0xABCD), 0) == 0xABCD)
}

test "bswap" {
    assert(bswap(cast(u8, 0x12)) == 0x12)
    assert(bswap(cast(u16, 0x1234)) == 0x3412)
    assert(bswap(cast(u32, 0x1234_5678)) == 0x7856_3412)
    assert(bswap(cast(u64, 0x0102_0304_0506_0708)) == 0x0807_0605_0403_0201)
}
