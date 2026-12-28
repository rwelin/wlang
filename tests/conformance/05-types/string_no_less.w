// rules: type.string.eq expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: string, b: string) -> bool { return a < b }
