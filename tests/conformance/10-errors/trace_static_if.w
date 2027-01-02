// rules: err.trace.source stmt.if.static
// kind: run
// the branches that stmt.if.static removes are not on any path: a call
// there does not end a direct read
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"
DEBUG :: false
show :: fn(w: *fmt.Writer) {
    buf: [40]errors.Entry
    es, inc := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % % %:%:%\n", e.kind, e.code, e.function, e.loc.file, e.loc.line, e.loc.col) }
    if inc { _ = fmt.print(w, "incomplete\n") }
    _ = fmt.print(w, "--\n")
}

f :: fn() -> Error { return Bad }
note :: fn() { }

g :: fn() -> Error {
    e := f()
    if DEBUG { note() }
    return e
}

main :: fn(sys: *System) -> int {
    e := g()
    if e != ok { show(sys.stdout) }
    return 0
}
