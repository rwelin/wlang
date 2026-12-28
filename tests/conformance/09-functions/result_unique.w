// rules: fn.result.unique
// kind: compile-error
// flags: --lib
f :: fn() -> (a: int, a: int) { return 1, 2 }
