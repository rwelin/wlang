// rules: err.trace.push assert.audit ct.trap.stmt
// kind: run
// flags: --audit=off
// a disabled audit that would be a trap statement is left out, in the
// trace's plan as in the code (a function returning an Error)
A :: error "a"
g :: fn(k: int) -> Error {
    if k == 1 { return A }
    return ok
}
f :: fn($T: type, k: int) -> Error {
    audit(field_info(T, 0).offset == 0)
    e := g(k)
    if e != ok { return e }
    return ok
}
main :: fn(sys: *System) -> int {
    e := f(int, 1)
    if e == A { return 7 }
    return 3
}
