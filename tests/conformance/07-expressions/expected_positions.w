// rules: expr.expected.positions expr.lit.optional expr.implicit.expected
// kind: run
fmt :: import "std/fmt"
Color :: enum u8 { red; green }
P :: struct { x: u8; c: Color }
f :: fn(x: u16) -> i8 { return -1 }
main :: fn(sys: *System) -> int {
    p := P.{ x = 255, c = .green }             // field types
    a := [2]i16.{ -32768, 32767 }              // element type
    b : u32 = 0
    b = 4000000000                             // assignment
    b += 1                                     // compound assignment
    o : ?P = .{ x = 1 }                        // optional of a struct
    v := f(65535)                              // parameter, result
    c : u8 = 1
    _ = fmt.print(sys.stdout, "% % % % % % %\n", p.x, a[0], b, unwrap(o).x, v, c + 254, len(a))
    switch c {
    case 255: _ = fmt.print(sys.stdout, "max\n")
    else: _ = fmt.print(sys.stdout, "other\n")
    }
    return 0
}
