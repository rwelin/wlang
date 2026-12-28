// rules: fn.placeholder.where
// kind: compile-error
// flags: --lib
f :: fn() -> (int, int) { return _, 1 }
