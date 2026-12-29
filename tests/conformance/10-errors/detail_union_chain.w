// rules: err.detail.bind err.detail.return err.detail.value
// kind: run
// three levels: each layer wraps its callee's detail and propagates the
// error code, and main inspects the chain
fmt :: import "std/fmt"
Short :: error "too short"
NoEq :: error "no '='"
LineD :: struct { pub line: int }
PairD :: struct { pub key: string; pub cause: union { empty; line: LineD } }
AppD :: struct { pub cause: union { empty; pair: PairD } }
check_line :: fn(s: string, n: int) -> Error(LineD) {
    if len(s) < 3 { return Short, LineD.{ line = n } }
    for c in s { if c == '=' { return ok } }
    return NoEq, LineD.{ line = n }
}
check_pair :: fn(key: string, s: string, n: int) -> Error(PairD) {
    err, ld := check_line(s, n)
    if err != ok { return err, PairD.{ key = key, cause = .line(ld) } }
    return ok
}
app :: fn(s: string) -> Error(AppD) {
    err, pd := check_pair("name", s, 4)
    if err != ok { return err, AppD.{ cause = .pair(pd) } }
    return ok
}
show :: fn(w: *fmt.Writer, err: Error, d: AppD) {
    switch d.cause {
    case .empty: _ = fmt.print(w, "%\n", error_message(err))
    case .pair(p):
        switch p.cause {
        case .empty: _ = fmt.print(w, "%: %\n", p.key, error_message(err))
        case .line(l): _ = fmt.print(w, "%: line %: %\n", p.key, l.line, error_message(err))
        }
    }
}
main :: fn(sys: *System) -> int {
    for s in [3]string.{ "ab", "abcd", "a=b" } {
        err, d := app(s)
        if err == NoEq || err == Short { show(sys.stdout, err, d) }
        if err == ok { _ = fmt.print(sys.stdout, "ok\n") }
    }
    return 0
}
