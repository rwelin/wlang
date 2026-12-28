// rules: decl.order.var decl.scope.undefined
// kind: compile-error
// flags: --lib
f :: fn() -> int {
    a := b
    b := 1
    return a
}
