// rules: expr.assignable
// kind: compile-error
// flags: --lib
f :: fn() {
    s : string = 'a'
}
