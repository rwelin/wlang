// rules: type.float.no_rem expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: f64, b: f64) -> f64 { return a % b }
