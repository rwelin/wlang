// rules: err.detail.eval stmt.defer.return_order
// kind: run
// the detail operand is evaluated before the function's defers run
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub seen: int }
State :: struct { n: int; out: *fmt.Writer }
mark :: fn(s: *State, what: string) -> int {
    s.n += 1
    _ = fmt.print(s.out, "% %\n", s.n, what)
    return s.n
}
f :: fn(s: *State) -> Error(D) {
    defer _ = mark(s, "defer")
    return Bad, D.{ seen = mark(s, "detail") }
}
main :: fn(sys: *System) -> int {
    s := State.{ out = sys.stdout }
    err, d := f(&s)
    _ = fmt.print(sys.stdout, "% %\n", err, d.seen)
    return 0
}
