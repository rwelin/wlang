// rules: fn.placeholder.not_ok
// kind: compile-error
// flags: --lib
f :: fn() -> (int, Error) { return _, ok }
