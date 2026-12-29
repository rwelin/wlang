// rules: ct.known.def ct.known.fold
// kind: run
// a field or element of a comptime-known zero aggregate (T.{}) is
// comptime-known
fmt :: import "std/fmt"
S :: struct { a: int; b: bool }
Z :: S.{}
A :: [3]int.{}
X :: Z.a
Y :: A[2]
B :: Z.b
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", X, Y, B)
    return 0
}
