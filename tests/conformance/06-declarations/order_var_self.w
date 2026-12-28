// rules: decl.order.var decl.scope.undefined
// kind: compile-error
// flags: --lib
// a variable is visible only from the end of its declaration
f :: fn() -> int {
    a := a + 1
    return a
}
