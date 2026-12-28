// rules: expr.addr.forbidden
// kind: compile-error
// flags: --lib
K :: 3
f :: fn() -> *int { return &K }
