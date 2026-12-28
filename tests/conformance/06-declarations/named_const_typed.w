// rules: expr.named_const.typed expr.op.mismatch
// kind: compile-error
// flags: --lib
// N has type int: it is not an untyped literal
N :: 10
f :: fn(x: u8) -> u8 { return x + N }
