// rules: fn.placeholder.where
// kind: compile-error
// flags: --lib
f :: fn() -> (int, Error) { return 1, _ }
