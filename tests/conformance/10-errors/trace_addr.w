// rules: err.trace.source err.trace.push
// kind: run
// an Error local whose address is taken is never a direct read: its
// return starts a new trace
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

f :: fn() -> Error { return Bad }
set :: fn(p: *Error) { }

g :: fn() -> Error {
    e := f()
    set(&e)
    return e
}

h :: fn() -> Error {
    e := f()
    return e
}

main :: fn(sys: *System) -> int {
    e1 := g()
    if e1 != ok { show(sys.stdout) }
    e2 := h()
    if e2 != ok { show(sys.stdout) }
    return 0
}
