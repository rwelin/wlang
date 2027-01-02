// rules: err.trace.effect fn.contract.pure
// kind: compile-error
// flags: --lib
// reading the trace is impure, so a contract condition cannot
errors :: import "std/errors"
seen :: fn() -> bool {
    buf: [4]errors.Entry
    es, _ := errors.trace(buf[..])
    return len(es) > 0
}
f :: fn() { assert(seen()) }
