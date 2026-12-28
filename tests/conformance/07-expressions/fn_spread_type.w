// rules: expr.assignable
// kind: compile-error
// flags: --lib
sum :: fn(xs: ..int) -> int { return 0 }
f :: fn(s: []u8) -> int { return sum(..s) }
