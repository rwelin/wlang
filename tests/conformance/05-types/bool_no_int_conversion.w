// rules: type.bool.ops expr.conv.table
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> bool { return cast(bool, x) }
