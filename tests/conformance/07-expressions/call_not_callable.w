// rules: expr.call.callee
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int { return x(1) }
