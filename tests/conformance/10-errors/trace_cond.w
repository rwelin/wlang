// rules: err.trace.cond err.trace.effect
// kind: run
// calls in contract conditions, including failing ones, change neither
// the trace nor the held record
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"
Other :: error "other"
show :: fn(w: *fmt.Writer) {
    buf: [40]errors.Entry
    es, inc := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % % %:%:%\n", e.kind, e.code, e.function, e.loc.file, e.loc.line, e.loc.col) }
    if inc { _ = fmt.print(w, "incomplete\n") }
    _ = fmt.print(w, "--\n")
}

probe :: fn(x: int) -> Error {
    if x > 0 { return Other }
    return ok
}
failed :: fn(x: int) -> bool { return probe(x) != ok }

f :: fn(x: int) -> Error
    requires failed(x) || x <= 0
    ensures failed(x)
{
    return Bad
}

main :: fn(sys: *System) -> int {
    e := f(1)
    if e != ok {
        assert(failed(2))
        show(sys.stdout)
    }
    return 0
}
