// rules: err.trace.source err.trace.push
// kind: run
// directness through loops: a labeled break from an inner loop carries
// the inner state to the outer loop's exit; a call on another path to
// the exit ends it (the paths join)
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"

f :: fn(x: int) -> Error {
    if x == 4 { return Bad }
    return ok
}
note :: fn() { }

show :: fn(w: *fmt.Writer) {
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % %:%\n", e.kind, e.function, e.loc.line, e.loc.col) }
    _ = fmt.print(w, "--\n")
}

// every path to the return has a result of f as its last event
direct :: fn() -> Error {
    e := f(0)
    outer: for i in 0..3 {
        for j in 0..3 {
            e = f(i * 3 + j)
            if e != ok { break outer }
        }
    }
    return e
}

// the normal exit of the outer loop passes a call after the assignment
joined :: fn() -> Error {
    e := f(0)
    outer: for i in 0..3 {
        for j in 0..3 {
            e = f(i * 3 + j)
            if e != ok { break outer }
        }
        note()
    }
    return e
}

main :: fn(sys: *System) -> int {
    e1 := direct()
    if e1 != ok { show(sys.stdout) }
    e2 := joined()
    if e2 != ok { show(sys.stdout) }
    return 0
}
