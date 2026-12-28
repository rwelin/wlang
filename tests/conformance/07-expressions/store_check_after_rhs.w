// rules: expr.order.checks trap.loc.rules
// kind: trap
// a[i] = f(): a, i and f() are evaluated before the bounds check
io :: import "std/io"
f :: fn(w: *io.Writer) -> int {
    _ = io.write_str(w, "f ran\n")
    return 1
}
main :: fn(sys: *System) -> int {
    a := [2]int.{ 0, 0 }
    i := 5
    a[i] = f(sys.stdout)
    return 0
}
