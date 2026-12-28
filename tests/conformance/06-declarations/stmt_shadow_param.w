// rules: decl.shadow.local
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    x := 2
}
