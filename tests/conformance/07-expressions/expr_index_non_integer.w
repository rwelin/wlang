// rules: expr.index.types
// kind: compile-error
// flags: --lib
f :: fn(a: []int) -> int { return a[1.5] }
