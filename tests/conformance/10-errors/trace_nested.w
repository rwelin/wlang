// rules: err.trace.source err.trace.handler err.trace.push
// kind: run
// an outer handler's error returned from an inner handler continues the
// outer error's trace; a direct read inside a handler is a source
errors :: import "std/errors"
fmt :: import "std/fmt"

A :: error "a"
B :: error "b"
show :: fn(w: *fmt.Writer) {
    buf: [40]errors.Entry
    es, inc := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % % %:%:%\n", e.kind, e.code, e.function, e.loc.file, e.loc.line, e.loc.col) }
    if inc { _ = fmt.print(w, "incomplete\n") }
    _ = fmt.print(w, "--\n")
}

fa :: fn() -> Error { return A }
fb :: fn() -> Error { return B }

outer :: fn() -> Error {
    fa() else err {
        fb() else {
            return err
        }
        return ok
    }
    return ok
}

inner :: fn() -> Error {
    fa() else {
        e := fb()
        return e
    }
    return ok
}

main :: fn(sys: *System) -> int {
    e1 := outer()
    if e1 != ok { show(sys.stdout) }
    e2 := inner()
    if e2 != ok { show(sys.stdout) }
    return 0
}
