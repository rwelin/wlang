// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: int) -> bool { return a && true }
