// rules: expr.op.mismatch type.int.same
// kind: compile-error
// flags: --lib
f :: fn(a: i32, b: i64) -> i64 { return a + b }
