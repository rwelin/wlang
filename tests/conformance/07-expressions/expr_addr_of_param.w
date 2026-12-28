// rules: expr.addr.forbidden fn.param.immutable
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> *int { return &x }
