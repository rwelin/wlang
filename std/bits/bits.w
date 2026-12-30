// std/bits: bit operations on unsigned integers (spec §18.9, std.bits.api).
// Each function takes any unsigned integer type T (u8, u16, u32, u64,
// uint); W is the bit width of T. Every result is exact and the same on
// every backend; a backend may implement a call as one instruction.

// The number of zero bits above the highest one bit (W for 0).
pub clz :: fn(x: $T) -> int  requires is_unsigned(T) {
    return clz64(cast(u64, x)) - (64 - size_of(T) * 8)
}

// The number of zero bits below the lowest one bit (W for 0).
pub ctz :: fn(x: $T) -> int  requires is_unsigned(T) {
    if x == 0 { return size_of(T) * 8 }
    v := cast(u64, x)
    return 63 - clz64(v & (0 -% v))
}

// The number of one bits.
pub popcount :: fn(x: $T) -> int  requires is_unsigned(T) {
    v := cast(u64, x)
    v = v - (v >> 1 & 0x5555_5555_5555_5555)
    v = (v & 0x3333_3333_3333_3333) + (v >> 2 & 0x3333_3333_3333_3333)
    v = (v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F
    return cast(int, (v *% 0x0101_0101_0101_0101) >> 56)
}

// x rotated left by k bits; k may be any int (it is taken modulo W, so a
// negative k rotates right).
pub rotl :: fn(x: $T, k: int) -> T  requires is_unsigned(T) {
    w := size_of(T) * 8
    r := k % w
    if r < 0 { r += w }
    if r == 0 { return x }
    return x << r | x >> (w - r)
}

// x rotated right by k bits (rotl(x, -k)).
pub rotr :: fn(x: $T, k: int) -> T  requires is_unsigned(T) {
    w := size_of(T) * 8
    r := k % w
    if r < 0 { r += w }
    if r == 0 { return x }
    return x >> r | x << (w - r)
}

// x with its bytes in reverse order (x itself for u8).
pub bswap :: fn(x: $T) -> T  requires is_unsigned(T) {
    v := cast(u64, x)
    v = (v & 0x00FF_00FF_00FF_00FF) << 8 | (v >> 8 & 0x00FF_00FF_00FF_00FF)
    v = (v & 0x0000_FFFF_0000_FFFF) << 16 | (v >> 16 & 0x0000_FFFF_0000_FFFF)
    v = v << 32 | v >> 32
    return cast(T, v >> (64 - size_of(T) * 8))
}

// True for the unsigned integer types (the constraint of every function here).
pub is_unsigned :: fn($T: type) -> bool {
    return T == u8 || T == u16 || T == u32 || T == u64 || T == uint
}

clz64 :: fn(x: u64) -> int {
    if x == 0 { return 64 }
    n := 0
    v := x
    if v & 0xFFFF_FFFF_0000_0000 == 0 { n += 32; v <<= 32 }
    if v & 0xFFFF_0000_0000_0000 == 0 { n += 16; v <<= 16 }
    if v & 0xFF00_0000_0000_0000 == 0 { n += 8; v <<= 8 }
    if v & 0xF000_0000_0000_0000 == 0 { n += 4; v <<= 4 }
    if v & 0xC000_0000_0000_0000 == 0 { n += 2; v <<= 2 }
    if v & 0x8000_0000_0000_0000 == 0 { n += 1 }
    return n
}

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
