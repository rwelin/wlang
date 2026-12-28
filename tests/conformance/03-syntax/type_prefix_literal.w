// rules: syn.expr.type_prefix
// kind: run
fmt :: import "std/fmt"
Node :: struct { v: int }
main :: fn(sys: *System) -> int {
    a := [3]int.{ 1, 2, 3 }          // the literal applies to [3]int
    b := [_]int.{ 4, 5 }             // and to [_]int
    _ = fmt.print(sys.stdout, "% %\n", a[2], b[1])
    return 0
}
