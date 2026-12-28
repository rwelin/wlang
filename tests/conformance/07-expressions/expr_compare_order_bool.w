// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: bool, b: bool) -> bool { return a < b }
