// rules: err.trace.handler stmt.if.static
// kind: run
// comptime-known conditions are removed from an if chain first: the
// chain's first condition is then `e == ok`, and the block that ends it
// (the final else, or a selected branch) is its guarded final else
errors :: import "std/errors"
fmt :: import "std/fmt"

A :: error "a"
DEBUG :: false
ALWAYS :: true

fa :: fn() -> Error { return A }
note :: fn(n: *int) { n.* += 1 }

// a static condition before `e == ok`
static_first :: fn(n: *int) -> Error {
    e := fa()
    if DEBUG { note(n); return ok } else if e == ok { return ok } else {
        note(n)
        return e
    }
}

// a false static condition before the final else
static_false :: fn(n: *int) -> Error {
    e := fa()
    if e == ok { return ok } else if DEBUG { note(n); return ok } else {
        note(n)
        return e
    }
}

// a true static condition: its block ends the chain
static_true :: fn(n: *int) -> Error {
    e := fa()
    if e == ok { return ok } else if ALWAYS {
        note(n)
        return e
    } else {
        return ok
    }
}

show :: fn(w: *fmt.Writer, tag: string) {
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    _ = fmt.print(w, "%:", tag)
    for x in es { _ = fmt.print(w, " % %", x.kind, x.function) }
    _ = fmt.print(w, "\n")
}

main :: fn(sys: *System) -> int {
    n := 0
    e1 := static_first(&n)
    if e1 != ok { show(sys.stdout, "static_first") }
    e2 := static_false(&n)
    if e2 != ok { show(sys.stdout, "static_false") }
    e3 := static_true(&n)
    if e3 != ok { show(sys.stdout, "static_true") }
    return 0
}
