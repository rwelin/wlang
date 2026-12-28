// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
S :: struct { x: int }
f :: fn(a: S, b: S) -> bool { return a == b }
