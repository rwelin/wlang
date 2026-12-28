// rules: type.struct.no_eq expr.op.undefined
// kind: compile-error
// flags: --lib
P :: struct { x: int }
f :: fn(a: P, b: P) -> bool { return a == b }
