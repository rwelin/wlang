// rules: std.bits.api
// kind: run
// the std/bits functions on each unsigned width
fmt :: import "std/fmt"
bits :: import "std/bits"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    a: u8 = 0x16
    b: u16 = 0x0F00
    c: u32 = 0x8000_00F1
    d: u64 = 0x0123_4567_89AB_CDEF
    z: u32 = 0
    _ = fmt.print(w, "clz % % % % %\n", bits.clz(a), bits.clz(b), bits.clz(c), bits.clz(d), bits.clz(z))
    _ = fmt.print(w, "ctz % % % % %\n", bits.ctz(a), bits.ctz(b), bits.ctz(c), bits.ctz(d), bits.ctz(z))
    _ = fmt.print(w, "popcount % % % % %\n", bits.popcount(a), bits.popcount(b), bits.popcount(c), bits.popcount(d), bits.popcount(z))
    _ = fmt.print(w, "rotl % % % %\n", bits.rotl(a, 3), bits.rotl(b, 12), bits.rotl(c, 1), bits.rotl(d, 68))
    _ = fmt.print(w, "rotr % % % %\n", bits.rotr(a, 3), bits.rotr(b, -4), bits.rotr(c, 33), bits.rotr(d, 4))
    _ = fmt.print(w, "bswap % % % %\n", bits.bswap(a), bits.bswap(b), bits.bswap(c), bits.bswap(d))
    return 0
}
