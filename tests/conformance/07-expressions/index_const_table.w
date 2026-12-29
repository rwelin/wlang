// rules: expr.index.types expr.index.trap decl.const.comptime
// kind: trap
// Constant tables (an array constant, an array field of a struct constant)
// indexed in a loop, then out of bounds.
fmt :: import "std/fmt"
T :: [8]u8.{ 1, 2, 3, 4, 5, 6, 7, 8 }
P :: struct { a: int; b: [4]int }
Q :: P.{ a = 1, b = .{ 50, 60, 70, 80 } }
S :: [3]string.{ "x", "yy", "zzz" }
main :: fn(sys: *System) -> int {
    s := 0
    n := 0
    for i in 0..100 {
        s += cast(int, T[i & 7]) + Q.b[i & 3] + Q.a
        n += len(S[i % 3])
    }
    _ = fmt.print(sys.stdout, "% %\n", s, n)
    k := 8
    return cast(int, T[k])
}
