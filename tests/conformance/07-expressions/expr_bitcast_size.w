// rules: expr.conv.table
// kind: compile-error
// flags: --lib
f :: fn(x: f32) -> u64 { return bitcast(u64, x) }
