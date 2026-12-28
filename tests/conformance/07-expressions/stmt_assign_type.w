// rules: expr.assignable
// kind: compile-error
// flags: --lib
f :: fn() {
    a := 1
    a = "x"
}
