// rules: err.trace.handler
// kind: run
// a switch on an error source: a clause that lists no value equal to ok
// is a handler, one that lists ok is not; the else clause is one only
// when some clause lists ok. A switch on a call is a handler too.
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"
Other :: error "other"
Third :: error "third"
Wrap :: error "wrap"

show :: fn(w: *fmt.Writer, name: string) {
    _ = fmt.print(w, "%:\n", name)
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    for x in es { _ = fmt.print(w, "  % % %\n", x.kind, x.function, x.loc.line) }
}

f :: fn(n: int) -> Error {
    if n == 1 { return Bad }
    if n == 2 { return Other }
    if n == 3 { return Third }
    return ok
}

// listed value, no ok anywhere: the else clause is no handler
no_ok :: fn(n: int) -> Error {
    e := f(n)
    switch e {
    case Bad: return Wrap
    else: if n == 2 { return Wrap }
    }
    return ok
}

// a clause lists ok: it is no handler, the others and else are
with_ok :: fn(n: int) -> Error {
    e := f(n)
    switch e {
    case ok, Other: if n == 2 { return Wrap }
    case Bad: return Wrap
    else: return Wrap
    }
    return ok
}

on_call :: fn() -> Error {
    switch f(1) {
    case Bad: return Wrap
    else:
    }
    return ok
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    e1 := no_ok(1)
    if e1 != ok { show(w, "no_ok Bad") }
    e2 := no_ok(2)
    if e2 != ok { show(w, "no_ok else") }
    e3 := with_ok(1)
    if e3 != ok { show(w, "with_ok Bad") }
    e4 := with_ok(2)
    if e4 != ok { show(w, "with_ok ok, Other") }
    e6 := with_ok(3)
    if e6 != ok { show(w, "with_ok else") }
    e5 := on_call()
    if e5 != ok { show(w, "on_call") }
    return 0
}
