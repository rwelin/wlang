// rules: ct.known.def ct.where.positions
// kind: run
// comptime-known expressions may be used where a constant is required
fmt :: import "std/fmt"
E :: enum { a; b; c }
P :: struct { n: int; s: string }
K :: P.{ n = 2, s = "abc" }
A :: [3]int.{ 1, 2, 3 }
O : ?int : 3
main :: fn(sys: *System) -> int {
    x : [len(A) + K.n]u8                         // len of an array, field of a constant struct
    y : [len(K.s) * A[1]]u8                      // len of a constant string, index of a constant array
    z : [size_of(P) / 8 + cast(int, E.c)]u8      // type query, cast of an enum member
    w : [max(1, min(4, abs(-3))) + len("é")]u8   // min/max/abs, len of a string literal (bytes)
    v : [unwrap(O) - 2]u8
    _ = fmt.print(sys.stdout, "% % % % %\n", len(x), len(y), len(z), len(w), len(v))
    return 0
}
