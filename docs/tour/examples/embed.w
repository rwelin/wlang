fmt :: import "std/fmt"

// A tiny 4x4 checkerboard bitmap, computed by the compiler and embedded in
// the program as read-only bytes.
checker :: fn() -> [16]u8 {
    t : [16]u8
    for i in 0..16 { t[i] = cast(u8, ((i / 4 + i % 4) % 2) * 255) }
    return t
}
BITMAP : bytes : cast(bytes, #run checker())

// bytes has no UTF-8 invariant, so any byte data fits, and a string is a
// bytes for free.
count :: fn(b: bytes, x: u8) -> int {
    n := 0
    for v in b {
        if v == x { n += 1 }
    }
    return n
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% bytes, % set, row 1: % % % %\n", len(BITMAP), count(BITMAP, 255),
        BITMAP[4], BITMAP[5], BITMAP[6], BITMAP[7])
    _ = fmt.print(sys.stdout, "% e-acute bytes\n", count(cast(bytes, "é and é"), 0xC3))
    return 0
}
