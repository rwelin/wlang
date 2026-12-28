// rules: expr.expected.positions expr.untyped.default
// kind: compile-error
// flags: --lib
// the type argument of cast is not an expected type: 5000000000 is an int
// and then cast to u32, which traps at compile time
x :: cast(u32, 5000000000)
