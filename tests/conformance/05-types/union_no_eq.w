// rules: type.union.no_eq expr.op.undefined
// kind: compile-error
// flags: --lib
U :: union { a: int; b }
f :: fn(x: U, y: U) -> bool { return x == y }
