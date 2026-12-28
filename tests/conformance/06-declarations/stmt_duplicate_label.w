// rules: decl.scope.labels
// kind: compile-error
// flags: --lib
f :: fn() {
    a: for i in 0..3 {
        a: for j in 0..3 { }
    }
}
