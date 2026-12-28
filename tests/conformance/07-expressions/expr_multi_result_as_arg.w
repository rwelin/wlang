// rules: expr.call.results
// kind: compile-error
// flags: --lib
g :: fn() -> (int, int) { return 1, 2 }
h :: fn(a: int, b: int) -> int { return a }
f :: fn() -> int { return h(g()) }
