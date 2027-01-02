// rules: err.trace.source err.trace.handler err.trace.push
// kind: run
// a test whose block is event-free keeps the error direct; a guarded
// block that does work ends its directness, so a later return of it
// starts a new trace; a switch on a direct read is a handler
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

step :: fn(x: int) -> Error {
    if x == 0 { return End }
    return Bad
}

note :: fn() { }

// event-free first block: the return continues step's trace
keep :: fn(x: int) -> Error {
    e := step(x)
    if e == End { return ok }
    if e != ok { return e }
    return ok
}

// a first block that calls: the return is a new trace
lose :: fn(x: int) -> Error {
    e := step(x)
    if e == Bad { note() }
    if e != ok { return e }
    return ok
}

// a switch clause is a handler of the direct read
sw :: fn(x: int) -> Error {
    e := step(x)
    switch e {
    case ok: return ok
    case End: return ok
    else: return e
    }
}

main :: fn(sys: *System) -> int {
    e1 := keep(1)
    if e1 != ok { show(sys.stdout) }
    e2 := lose(1)
    if e2 != ok { show(sys.stdout) }
    e3 := sw(1)
    if e3 != ok { show(sys.stdout) }
    return 0
}
