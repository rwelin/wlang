// rules: decl.scope.bindings decl.scope.undefined
// kind: compile-error
// flags: --lib
f :: fn() -> int {
    for i in 0..3 {}
    return i
}
