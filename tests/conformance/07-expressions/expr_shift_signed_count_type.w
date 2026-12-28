// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: int, b: f64) -> int { return a << b }
