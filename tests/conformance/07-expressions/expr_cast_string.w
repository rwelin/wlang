// rules: expr.conv.table
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> string { return cast(string, x) }
