// std/bits: bit operations on unsigned integers (spec §18.4, std.bits.api).
// Each function takes any unsigned integer type T (u8, u16, u32, u64,
// uint); W is the bit width of T. Every result is exact and the same on
// every backend; a backend may implement a call as one instruction.

// Returns the number of zero bits above the highest one bit of x (W for
// 0).
//
// Pure.
pub clz :: fn(x: $T) -> int  requires is_unsigned(T) {
    return clz64(cast(u64, x)) - (64 - size_of(T) * 8)
}

// Returns the number of zero bits below the lowest one bit of x (W for
// 0).
//
// Pure.
pub ctz :: fn(x: $T) -> int  requires is_unsigned(T) {
    if x == 0 { return size_of(T) * 8 }
    v := cast(u64, x)
    return 63 - clz64(v & (0 -% v))
}

// Returns the number of one bits of x.
//
// Pure.
pub popcount :: fn(x: $T) -> int  requires is_unsigned(T) {
    v := cast(u64, x)
    v = v - (v >> 1 & 0x5555_5555_5555_5555)
    v = (v & 0x3333_3333_3333_3333) + (v >> 2 & 0x3333_3333_3333_3333)
    v = (v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F
    return cast(int, (v *% 0x0101_0101_0101_0101) >> 56)
}

// Returns x rotated left by k bits; k may be any int (it is taken modulo
// W, so a negative k rotates right).
//
// Pure.
pub rotl :: fn(x: $T, k: int) -> T  requires is_unsigned(T) {
    w := size_of(T) * 8
    r := k % w
    if r < 0 { r += w }
    if r == 0 { return x }
    return x << r | x >> (w - r)
}

// Returns x rotated right by k bits: rotl(x, -k).
//
// Pure.
pub rotr :: fn(x: $T, k: int) -> T  requires is_unsigned(T) {
    w := size_of(T) * 8
    r := k % w
    if r < 0 { r += w }
    if r == 0 { return x }
    return x >> r | x << (w - r)
}

// Returns x with its bytes in reverse order (x itself for u8).
//
// Pure.
pub bswap :: fn(x: $T) -> T  requires is_unsigned(T) {
    v := cast(u64, x)
    v = (v & 0x00FF_00FF_00FF_00FF) << 8 | (v >> 8 & 0x00FF_00FF_00FF_00FF)
    v = (v & 0x0000_FFFF_0000_FFFF) << 16 | (v >> 16 & 0x0000_FFFF_0000_FFFF)
    v = v << 32 | v >> 32
    return cast(T, v >> (64 - size_of(T) * 8))
}

// Reports whether T is an unsigned integer type: the constraint of every
// function here.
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
