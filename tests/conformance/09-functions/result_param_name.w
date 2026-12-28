// rules: fn.result.unique
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> (x: int) { return x }
