// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: u32) -> u32 { return -a }
