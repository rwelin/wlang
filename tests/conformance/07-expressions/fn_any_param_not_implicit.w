// rules: expr.assignable
// kind: compile-error
// flags: --lib
g :: fn(a: any) {}
f :: fn() { g(1) }
