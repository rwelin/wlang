// rules: mem.variant.no_ref expr.addr.forbidden
// kind: compile-error
// flags: --lib
U :: union { n: int }
f :: fn() {
    u := U.n(1)
    p := &u.n
}
