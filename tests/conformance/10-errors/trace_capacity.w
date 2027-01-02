// rules: err.trace.capacity err.trace.read err.trace.of
// kind: run
// only the 32 records nearest the top are kept: a 40-level chain is
// incomplete, and a short buffer truncates (incomplete too)
errors :: import "std/errors"
fmt :: import "std/fmt"

Deep :: error "deep"

down :: fn(n: int) -> Error {
    if n == 0 { return Deep }
    return down(n - 1)
}

main :: fn(sys: *System) -> int {
    e := down(39)
    if e != ok {
        buf: [40]errors.Entry
        es, inc := errors.trace(buf[..])
        _ = fmt.print(sys.stdout, "% % % %\n", len(es), inc, es[0].loc.line, es[31].kind)
        small: [3]errors.Entry
        es2, inc2 := errors.trace(small[..])
        _ = fmt.print(sys.stdout, "% %\n", len(es2), inc2)
    }
    e2 := down(5)
    if e2 != ok {
        buf: [40]errors.Entry
        es, inc := errors.trace(buf[..])
        _ = fmt.print(sys.stdout, "% % %\n", len(es), inc, es[5].kind)
    }
    return 0
}
