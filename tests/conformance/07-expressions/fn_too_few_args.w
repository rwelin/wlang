// rules: expr.call.args
// kind: compile-error
// flags: --lib
g :: fn(a: int, b: int) {}
f :: fn() { g(1) }
