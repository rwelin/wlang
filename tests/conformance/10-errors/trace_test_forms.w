// rules: err.trace.handler err.trace.push
// kind: run
// the forms of an error test: `K != s`, `s == K` with K not ok, `A && B`
// with one test, `A || B` with both, an `else if`, the final `else` of a
// chain that begins `s == ok`; a chain whose conditions call another
// function first is no handler. A handler that returns a new error
// records `during` over its source's trace; a non-handler, `origin`.
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"
Other :: error "other"
Wrap :: error "wrap"

show :: fn(w: *fmt.Writer, name: string) {
    _ = fmt.print(w, "%:\n", name)
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    for x in es { _ = fmt.print(w, "  % % %\n", x.kind, x.function, x.loc.line) }
}

f :: fn() -> Error { return Bad }
yes :: fn() -> bool { return true }

k_ne :: fn() -> Error {
    e := f()
    if ok != e { return Wrap }
    return ok
}

eq_k :: fn() -> Error {
    e := f()
    if e == Bad { return Wrap }
    return ok
}

and_test :: fn(n: int) -> Error {
    e := f()
    if n > 0 && e != ok { return Wrap }
    return ok
}

or_test :: fn() -> Error {
    e := f()
    if e == Bad || e == Other { return Wrap }
    return ok
}

else_if :: fn(n: int) -> Error {
    e := f()
    if n > 5 {
        return ok
    } else if e != ok {
        return Wrap
    }
    return ok
}

final_else :: fn() -> Error {
    e := f()
    if e == ok {
        return ok
    } else {
        return Wrap
    }
}

called_first :: fn() -> Error {
    e := f()
    if yes() && e != ok { return Wrap }
    return ok
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    e1 := k_ne()
    if e1 != ok { show(w, "k_ne") }
    e2 := eq_k()
    if e2 != ok { show(w, "eq_k") }
    e3 := and_test(1)
    if e3 != ok { show(w, "and") }
    e4 := or_test()
    if e4 != ok { show(w, "or") }
    e5 := else_if(1)
    if e5 != ok { show(w, "else_if") }
    e6 := final_else()
    if e6 != ok { show(w, "final_else") }
    e7 := called_first()
    if e7 != ok { show(w, "called_first") }
    return 0
}
