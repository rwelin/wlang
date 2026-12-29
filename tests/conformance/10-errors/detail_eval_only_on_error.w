// rules: err.detail.eval err.detail.value
// kind: run
// the detail operand is evaluated after the error operand and only when
// the error is not ok, even with a non-literal error operand
fmt :: import "std/fmt"
Bad :: error "bad"
Log :: struct { n: int; out: *fmt.Writer }
note :: fn(l: *Log, what: string) -> int {
    l.n += 1
    _ = fmt.print(l.out, "eval %\n", what)
    return l.n
}
pick :: fn(l: *Log, fail: bool) -> Error {
    _ = note(l, "error")
    if fail { return Bad }
    return ok
}
D :: struct { pub seq: int }
f :: fn(l: *Log, fail: bool) -> (int, Error(D)) {
    return note(l, "value"), pick(l, fail), D.{ seq = note(l, "detail") }
}
main :: fn(sys: *System) -> int {
    l := Log.{ out = sys.stdout }
    v, err, d := f(&l, false)
    _ = fmt.print(sys.stdout, "% % %\n", v, err, d.seq)
    v, err, d = f(&l, true)
    _ = fmt.print(sys.stdout, "% % %\n", v, err, d.seq)
    _, err = f(&l, true)
    _ = fmt.print(sys.stdout, "% %\n", err, l.n)
    return 0
}
