// rules: expr.call.results
// kind: compile-error
// flags: --lib
g :: fn() -> (int, int) { return 1, 2 }
f :: fn() -> int { return g() + 1 }
