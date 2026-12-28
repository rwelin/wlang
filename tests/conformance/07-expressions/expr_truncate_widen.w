// rules: expr.conv.table
// kind: compile-error
// flags: --lib
f :: fn(x: u8) -> u16 { return truncate(u16, x) }
