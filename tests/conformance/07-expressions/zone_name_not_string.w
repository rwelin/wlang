// rules: expr.assignable
// kind: compile-error
// flags: --lib
f :: fn() {
    #zone 3 {}
}
