// rules: err.decl.where
// kind: compile-error
// flags: --lib
f :: fn() {
    E :: error "x"
}
