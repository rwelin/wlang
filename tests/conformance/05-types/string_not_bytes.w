// rules: type.string.utf8 expr.assignable
// kind: compile-error
// flags: --lib
f :: fn(b: []u8) -> string { return b }
