// rules: decl.scope.labels
// kind: compile-error
// flags: --lib
f :: fn() {
    l: for i in 0..3 {
        l: for j in 0..3 {}
    }
}
