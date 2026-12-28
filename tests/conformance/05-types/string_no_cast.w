// rules: type.string.utf8 expr.conv.table
// kind: compile-error
// flags: --lib
f :: fn(s: string) -> []u8 { return cast([]u8, s) }
