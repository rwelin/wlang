// rules: expr.call.results
// kind: compile-error
// flags: --lib
g :: fn() {}
f :: fn() { x := g() }
