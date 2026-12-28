// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn() {
    b : f64 = 1
    b %= 2
}
