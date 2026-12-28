// rules: expr.assignable
// kind: compile-error
// flags: --lib
f :: fn() {
    #count "c", "x"
}
