// rules: err.trace.push err.trace.handler
// kind: run
// a return holds its record while its defers and its detail operand run:
// a failing call in a defer and a handler there leave the record on top
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"
Close :: error "close failed"
D :: struct { pub n: int }
show :: fn(w: *fmt.Writer) {
    buf: [40]errors.Entry
    es, inc := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % % %:%:%\n", e.kind, e.code, e.function, e.loc.file, e.loc.line, e.loc.col) }
    if inc { _ = fmt.print(w, "incomplete\n") }
    _ = fmt.print(w, "--\n")
}

close :: fn() -> Error { return Close }

inner :: fn() -> Error { return Bad }

with_defer :: fn() -> Error {
    defer {
        e := close()
        if e != ok { _ = e }
    }
    defer _ = close()
    return inner()
}

detail_of :: fn() -> int {
    close() else { return 7 }
    return 0
}

with_detail :: fn() -> Error(D) {
    return Bad, D.{ n = detail_of() }
}

ensured :: fn(x: int) -> Error
    ensures x > 0
{
    defer _ = close()
    return inner()
}

main :: fn(sys: *System) -> int {
    e := with_defer()
    if e != ok { show(sys.stdout) }
    e2, d := with_detail()
    if e2 != ok {
        _ = fmt.print(sys.stdout, "%\n", d.n)
        show(sys.stdout)
    }
    e3 := ensured(1)
    if e3 != ok { show(sys.stdout) }
    return 0
}
