// rules: type.distinct.new expr.op.mismatch
// kind: compile-error
// flags: --lib
A :: distinct u32
B :: distinct u32
f :: fn(a: A, b: B) -> bool { return a == b }
