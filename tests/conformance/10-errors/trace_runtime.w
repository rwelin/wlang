// rules: err.trace.runtime err.trace.read
// kind: run
// a failure of the runtime is one origin record at the capability
// member's declaration
errors :: import "std/errors"
fmt :: import "std/fmt"
fs :: import "std/fs"

main :: fn(sys: *System) -> int {
    f, err := sys.fs.open(sys.fs.data, "no/such/file", .read)
    _ = f
    if err != ok {
        buf: [4]errors.Entry
        es, inc := errors.trace(buf[..])
        for e in es { _ = fmt.print(sys.stdout, "% % % %\n", e.kind, e.code, e.function, e.loc.file) }
        _ = fmt.print(sys.stdout, "%\n", inc)
    }
    return 0
}
