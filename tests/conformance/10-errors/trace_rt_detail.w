// rules: err.trace.runtime err.trace.handler err.detail.trace
// kind: run
// a capability call that receives its detail pushes the same record as
// one that does not, in both forms: `x, err, d := …` and
// `… else err, d { … }`
errors :: import "std/errors"
fmt :: import "std/fmt"

show :: fn(w: *fmt.Writer, tag: string) {
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    _ = fmt.print(w, "[%] %\n", tag, len(es))
    for e in es { _ = fmt.print(w, "  % % %\n", e.kind, e.code, e.function) }
}

main :: fn(sys: *System) -> int {
    f, err, d := sys.fs.open(sys.fs.data, "no/such/file", .read)
    _ = f
    if err != ok { show(sys.stdout, "define") }
    _ = fmt.print(sys.stdout, "op %\n", d.op)
    g := sys.fs.open(sys.fs.data, "no/such/other", .read) else err2, d2 {
        show(sys.stdout, "else")
        _ = fmt.print(sys.stdout, "% op %\n", err2, d2.op)
        return 0
    }
    _ = g
    return 1
}
