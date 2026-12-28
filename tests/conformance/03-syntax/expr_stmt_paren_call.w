// rules: syn.simple.shape stmt.expr.call
// kind: compile-error
// flags: --lib
main :: fn() {
    (f())
}
