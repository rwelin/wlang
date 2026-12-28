// rules: fn.variadic.not_ct
// kind: compile-error
// flags: --lib
f :: fn($xs: ..int) -> int { return 0 }
