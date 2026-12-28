// rules: expr.op.mismatch type.int.same
// kind: compile-error
// flags: --lib
f :: fn(a: i32, b: i64) -> bool { return (a) * 2 == b }
