// rules: type.bool.ops expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> bool { return !x }
