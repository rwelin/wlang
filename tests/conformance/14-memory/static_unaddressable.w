// rules: mem.static.unaddressable expr.addr.forbidden
// kind: compile-error
// flags: --lib
K :: 5
f :: fn() -> *int { return &K }
