// rules: err.trace.read err.trace.push err.trace.handler
// kind: run
// a handled error that is dropped (continue, break, return ok, falling
// off the handler) never appears in a later trace; with nothing held the
// trace is empty
errors :: import "std/errors"
fmt :: import "std/fmt"

End :: error "end"
Bad :: error "bad"
show :: fn(w: *fmt.Writer) {
    buf: [40]errors.Entry
    es, inc := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % % %:%:%\n", e.kind, e.code, e.function, e.loc.file, e.loc.line, e.loc.col) }
    if inc { _ = fmt.print(w, "incomplete\n") }
    _ = fmt.print(w, "--\n")
}

next :: fn(i: int) -> (int, Error) {
    if i >= 3 { return 0, End }
    if i == 1 { return 0, Bad }
    return i, ok
}

fail :: fn() -> Error { return Bad }

count :: fn(w: *fmt.Writer) -> int {
    n := 0
    for i in 0..10 {
        v, e := next(i)
        if e == End { break }
        if e != ok {
            show(w)
            continue
        }
        n += v
    }
    return n
}

ignore :: fn() -> Error {
    fail() else { return ok }
    return ok
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", count(sys.stdout))
    show(sys.stdout)                        // nothing held
    _ = ignore()
    e := fail()
    if e != ok { show(sys.stdout) }         // only fail's record
    return 0
}
