// The examples of std/bits, shown in its reference (std/STYLE.md §11).
bits :: import "std/bits"

test "example: bits" {
    x: u8 = 0b0001_0110
    assert(bits.popcount(x) == 3 && bits.clz(x) == 3 && bits.ctz(x) == 1)
    assert(bits.rotl(x, 4) == 0b0110_0001 && bits.bswap(cast(u16, 0x1234)) == 0x3412)
}
