// rules: stmt.assign.order expr.order.ltr
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := 1
    b := 2
    a, b = b, a
    xs := [3]int.{ 10, 20, 30 }
    i := 0
    i, xs[i] = 2, 99            // the place xs[i] is evaluated before any store
    _ = fmt.print(sys.stdout, "% % % % %\n", a, b, i, xs[0], xs[2])
    return 0
}
