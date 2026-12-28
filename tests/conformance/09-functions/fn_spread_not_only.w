// rules: fn.variadic.spread_rules
// kind: compile-error
// flags: --lib
sum :: fn(xs: ..int) -> int { return 0 }
f :: fn(s: []int) -> int { return sum(1, ..s) }
