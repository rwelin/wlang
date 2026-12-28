// rules: expr.untyped.int expr.untyped.fit
// kind: compile-error
// flags: --lib
f :: fn() {
    x : u8 = 256
}
