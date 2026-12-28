// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: f64) -> f64 { return a % 2.0 }
