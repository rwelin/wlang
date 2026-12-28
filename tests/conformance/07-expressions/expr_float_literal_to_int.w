// rules: expr.assignable
// kind: compile-error
// flags: --lib
f :: fn() {
    x : int = 2.5
}
