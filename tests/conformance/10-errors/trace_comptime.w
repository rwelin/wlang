// rules: err.trace.stack err.trace.off err.trace.source
// kind: run
// flags: --error-trace=off
// a compile-time evaluation is its own thread of execution and keeps its
// trace with --error-trace=off; the function outside it holds nothing
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"
f :: fn() -> Error { return Bad }
g :: fn() -> Error { return f() }

depth :: fn() -> int {
    e := g()
    if e != ok {
        buf: [8]errors.Entry
        es, _ := errors.trace(buf[..])
        return len(es)
    }
    return -1
}

main :: fn(sys: *System) -> int {
    N :: #run depth()
    _ = fmt.print(sys.stdout, "% %\n", N, depth())
    return 0
}
