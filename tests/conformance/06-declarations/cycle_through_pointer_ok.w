// rules: decl.order.cycle type.struct.recursive
// kind: run
fmt :: import "std/fmt"
A :: struct { b: ?*B; n: int }
B :: struct { a: *A; xs: []A }
main :: fn(sys: *System) -> int {
    a := A.{ n = 1 }
    b := B.{ a = &a }
    a.b = &b
    _ = fmt.print(sys.stdout, "% %\n", unwrap(a.b).a.n, size_of(A))
    return 0
}
