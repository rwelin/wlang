// rules: expr.conv.implicit expr.assignable
// kind: compile-error
// flags: --lib
f :: fn(x: u8) -> u16 { return x }
