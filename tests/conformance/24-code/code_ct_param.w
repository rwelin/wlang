// rules: code.type.ct_only
// kind: compile-error
// flags: --lib
// A $ parameter cannot have type code.
f :: fn($c: code) -> int { return 1 }
