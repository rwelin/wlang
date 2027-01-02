// rules: err.trace.runtime err.trace.push
// kind: run
// code outside the runtime that it calls follows the rules as usual: a
// failing allocator's own records are removed when the capability
// member that called it fails (a new error of the runtime, at the
// member's declaration); a handler that the allocator holds does not
// leak out
errors :: import "std/errors"
fmt :: import "std/fmt"
raw :: import "std/raw"
core :: import "std/core"

Refused :: error "refused"

refuse :: fn() -> Error { return Refused }

no_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error) {
    e := refuse()
    if e != ok { return _, core.OutOfMemory }   // during refuse's error
    b: raw.Block
    return b, ok
}
no_free :: unsafe fn(data: any, block: raw.Block) { }

main :: fn(sys: *System) -> int {
    a := Allocator.{ data = to_any(sys), alloc = no_alloc, free = no_free }
    names, err := sys.fs.list_dir(sys.fs.data, &a, ".")
    _ = names
    if err != ok {
        buf: [8]errors.Entry
        es, inc := errors.trace(buf[..])
        _ = fmt.print(sys.stdout, "%\n", err)
        for x in es { _ = fmt.print(sys.stdout, "% % %\n", x.kind, x.code, x.function) }
        _ = fmt.print(sys.stdout, "%\n", inc)
    }
    return 0
}
