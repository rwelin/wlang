// rules: err.trace.handler err.trace.push ct.trap.stmt
// kind: run
// handlers that return, with a defer holding a trap statement: the shared
// return block is split by the releases (a gate fixture of
// tools/trace_gate.sh: the success path's copy is OFF's code)
ast :: import "std/ast"
fmt :: import "std/fmt"
errors :: import "std/errors"
A :: error "a"
B :: error "b"
g :: fn(k: int) -> Error {
    if k == 1 { return A }
    if k == 2 { return B }
    return ok
}
cnt :: fn() -> int {
    buf: [16]errors.Entry
    es, _ := errors.trace(buf[..])
    return len(es)
}
first_name :: fn($t: type) -> string { return field_info(t, 0).name }
m :: fn(n: int) -> code { return ast.int_lit(cast(u64, n)) }
// a trap statement in a defer, under a run-time condition
f1 :: fn($T: type, k: int, deep: bool) -> Error {
    defer { if deep { _ = field_info(T, 0).offset } }
    e := g(k)
    if e != ok {
        _ = cnt()
        return e
    }
    g(k + 1) else err {
        _ = cnt()
        return err
    }
    return ok
}
// an else-if that traps, then handlers after the chain
f2 :: fn($T: type, k: int, deep: bool) -> Error {
    e := g(k)
    if e == ok {
        _ = 1
    } else if deep && field_info(T, 0).offset == 0 {
        return e
    } else if k == 9 {
        _ = field_info(T, 0).offset
        return e
    } else {
        _ = cnt()
        return e
    }
    g(k + 1) else err { _ = cnt(); return err }
    return ok
}
// a macro whose argument traps, inside a handler
f3 :: fn($T: type, k: int, deep: bool) -> Error {
    g(k) else err {
        if deep { _ = @m(len(first_name(T))) }
        _ = cnt()
        g(k + 1) else e2 {
            return e2
        }
        return err
    }
    return ok
}
// a trap statement in a loop body in a handler, with continue
f4 :: fn($T: type, n: int, deep: bool) -> Error {
    for i in 0..n {
        g(i) else err {
            if deep { _ = field_info(T, 0).offset; continue }
            if i > 1 { return err }
            _ = cnt()
            continue
        }
    }
    return ok
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    for k in 0..4 {
        e1 := f1(int, k, false)
        e2 := f2(int, k, false)
        e3 := f3(int, k, false)
        e4 := f4(int, k, false)
        _ = fmt.print(w, "% % % % % %\n", k, e1, e2, e3, e4, cnt())
    }
    if len(sys.args) > 1 { _ = f1(int, 1, true) }
    return 0
}
