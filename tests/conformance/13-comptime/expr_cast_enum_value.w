// rules: ct.known.fold
// kind: compile-error
// flags: --lib
E :: enum { a = 1; b = 3 }
f :: fn() -> E { return cast(E, 2) }
