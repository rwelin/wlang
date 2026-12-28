// rules: decl.scope.bindings decl.scope.undefined
// kind: compile-error
// flags: --lib
f :: fn(o: ?int) -> int {
    if v := o { return v }
    return v
}
