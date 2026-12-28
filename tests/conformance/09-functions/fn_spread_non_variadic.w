// rules: fn.variadic.spread_rules
// kind: compile-error
// flags: --lib
g :: fn(xs: []int) -> int { return 0 }
f :: fn(s: []int) -> int { return g(..s) }
