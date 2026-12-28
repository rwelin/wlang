// rules: fn.contract.bool
// kind: compile-error
// flags: --lib
g :: fn(x: int) requires x {}
