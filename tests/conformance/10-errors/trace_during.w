// rules: err.trace.push err.trace.handler err.trace.of
// kind: run
// an error created while another is held is `during`, and its trace
// continues with the held error's trace; returning the handled error
// itself propagates it
errors :: import "std/errors"
fmt :: import "std/fmt"

NotFound :: error "not found"
Fallback :: error "fallback failed"
show :: fn(w: *fmt.Writer) {
    buf: [40]errors.Entry
    es, inc := errors.trace(buf[..])
    for e in es { _ = fmt.print(w, "% % % %:%:%\n", e.kind, e.code, e.function, e.loc.file, e.loc.line, e.loc.col) }
    if inc { _ = fmt.print(w, "incomplete\n") }
    _ = fmt.print(w, "--\n")
}

open :: fn(name: string) -> Error {
    if name != "" { return NotFound }
    return ok
}

read_user :: fn() -> Error { return open("user") }

read_default :: fn(fail: bool) -> Error {
    if fail { return Fallback }
    return ok
}

// a fallback that fails: during, on read_user's record
load :: fn(w: *fmt.Writer) -> Error {
    read_user() else {
        return read_default(true)
    }
    return ok
}

// the handled error itself, after other work in the handler
load2 :: fn(w: *fmt.Writer) -> Error {
    read_user() else err {
        _ = fmt.print(w, "handling %\n", err)
        return err
    }
    return ok
}

main :: fn(sys: *System) -> int {
    e := load(sys.stdout)
    if e != ok { show(sys.stdout) }
    e2 := load2(sys.stdout)
    if e2 != ok { show(sys.stdout) }
    return 0
}
