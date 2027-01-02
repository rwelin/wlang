// rules: err.trace.read err.trace.push err.trace.source err.trace.of
// kind: run
// forwarding returns keep the whole path: `return f()`, a direct read
// returned at once, `else return`
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"

show :: fn(w: *fmt.Writer) {
    buf: [40]errors.Entry
    es, inc := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % % %:%:%\n", e.kind, e.code, e.function, e.loc.file, e.loc.line, e.loc.col) }
    if inc { _ = fmt.print(w, "incomplete\n") }
    _ = fmt.print(w, "--\n")
}

leaf :: fn(x: int) -> (int, Error) {
    if x > 2 { return 0, Bad }
    return x, ok
}

fwd :: fn(x: int) -> (int, Error) { return leaf(x) }

direct :: fn(x: int) -> (int, Error) {
    v, e := fwd(x)
    return v, e
}

tested :: fn(x: int) -> (int, Error) {
    v, e := direct(x)
    if e != ok { return 0, e }
    return v + 1, ok
}

top :: fn(x: int) -> (int, Error) {
    v := tested(x) else return
    return v, ok
}

main :: fn(sys: *System) -> int {
    v := top(1) else { return 1 }
    _ = fmt.print(sys.stdout, "%\n", v)
    w, e := top(5)
    if e != ok { show(sys.stdout) }
    _ = w
    return 0
}
