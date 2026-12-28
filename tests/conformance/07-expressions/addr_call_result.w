// rules: expr.addr.forbidden
// kind: compile-error
// flags: --lib
g :: fn() -> int { return 1 }
f :: fn() -> *int { return &g() }
