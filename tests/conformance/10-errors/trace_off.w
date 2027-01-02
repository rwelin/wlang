// rules: err.trace.off ct.build.option
// kind: run
// flags: --error-trace=off
// with --error-trace=off nothing is held and every trace is empty
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"
f :: fn() -> Error { return Bad }
g :: fn() -> Error { return f() }

main :: fn(sys: *System) -> int {
    e := g()
    if e != ok {
        buf: [4]errors.Entry
        es, inc := errors.trace(buf[..])
        _ = fmt.print(sys.stdout, "% % %\n", len(es), inc, build_option("error_trace"))
    }
    return 0
}
