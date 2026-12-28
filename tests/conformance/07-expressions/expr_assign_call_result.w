// rules: expr.place.assign
// kind: compile-error
// flags: --lib
g :: fn() -> int { return 1 }
f :: fn() { g() = 1 }
