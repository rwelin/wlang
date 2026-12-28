// rules: expr.call.type_conv
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> u8 { return u8(x) }
