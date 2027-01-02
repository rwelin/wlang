// rules: err.trace.source err.trace.push err.trace.read
// kind: run
// generic instances and function values: a call through a function
// value is an error source like any call; each entry names the function
// instance, and the plan is made per instance (a comptime-known branch
// in one instance is a call, in the other nothing)
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"

leaf :: fn(x: int) -> Error {
    if x > 0 { return Bad }
    return ok
}

note :: fn() { }

// with T = int the note() call comes between the call and the return: a
// new trace; with T = bool it is not there: the path continues
pass :: fn(x: int, tag: $T) -> Error {
    e := leaf(x)
    if T == int { note() }
    return e
}

through :: fn(g: fn(x: int) -> Error, x: int) -> Error { return g(x) }

show :: fn(w: *fmt.Writer) {
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    for x in es { _ = fmt.print(w, "% %\n", x.kind, x.function) }
    _ = fmt.print(w, "--\n")
}

main :: fn(sys: *System) -> int {
    e1 := pass(1, 0)
    if e1 != ok { show(sys.stdout) }
    e2 := pass(1, true)
    if e2 != ok { show(sys.stdout) }
    e3 := through(leaf, 1)
    if e3 != ok { show(sys.stdout) }
    return 0
}
