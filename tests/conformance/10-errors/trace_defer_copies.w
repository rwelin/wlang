// rules: err.trace.handler err.trace.source stmt.defer.return_order
// kind: run
// each copy of a defer body decides on its own paths: at the return
// after `_ = h()` the test in the defer is no handler (nothing held), at
// the return before it it is; a copy that lowering drops (type_id traps
// at compile time) lends its decision to no other copy
errors :: import "std/errors"
fmt :: import "std/fmt"

A :: error "a"
B :: error "b"
g :: fn(x: int) -> Error {
    if x > 0 { return A }
    return ok
}
h :: fn() -> Error { return B }
count :: fn() -> int {
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    if len(es) == 0 { return 0 }
    if es[0].code == A { return 100 + len(es) }
    return 200 + len(es)
}
f :: fn(c: bool, out: *int) -> int {
    e := g(1)
    defer {
        if e != ok { out.* = count() }
    }
    if c {
        x := type_id(int)
        _ = x
        return 1
    }
    _ = h()
    return 2
}
run_f :: fn() -> int {
    n := -1
    _ = f(false, &n)
    return n
}
run_t :: fn() -> int {
    n := -1
    _ = f(true, &n)
    return n
}
main :: fn(sys: *System) -> int {
    N :: #run run_f()
    _ = fmt.print(sys.stdout, "ct % rt % %\n", N, run_f(), run_t())
    return 0
}
