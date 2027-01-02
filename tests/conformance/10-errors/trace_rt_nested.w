// rules: err.trace.runtime err.trace.push err.trace.handler
// kind: run
// a failure of the runtime while an error is held is `during` it, and a
// handler of a runtime failure holds its record like any other
errors :: import "std/errors"
fmt :: import "std/fmt"

Missing :: error "missing"

lookup :: fn() -> Error { return Missing }

show :: fn(w: *fmt.Writer) {
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    for x in es { _ = fmt.print(w, "% % %\n", x.kind, x.code, x.function) }
    _ = fmt.print(w, "--\n")
}

fallback :: fn(sys: *System) -> Error {
    e := lookup()
    if e != ok {
        _, err := sys.fs.open(sys.fs.data, "no/such/file", .read)
        if err != ok {
            show(sys.stdout)                    // the runtime's record, during lookup's
            _, err2 := sys.fs.open(sys.fs.data, "no/such/other", .read)
            if err2 != ok { show(sys.stdout) }  // again during: the held record is err's
            return err
        }
    }
    return ok
}

main :: fn(sys: *System) -> int {
    e := fallback(sys)
    if e != ok { show(sys.stdout) }
    return 0
}
