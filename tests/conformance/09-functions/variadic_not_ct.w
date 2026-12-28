// rules: fn.variadic.not_ct
// kind: compile-error
// flags: --lib
f :: fn(xs: ..type) -> int { return 0 }
