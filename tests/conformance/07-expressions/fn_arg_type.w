// rules: expr.assignable
// kind: compile-error
// flags: --lib
g :: fn(a: string) {}
f :: fn() { g(1) }
