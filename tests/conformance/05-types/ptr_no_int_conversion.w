// rules: type.ptr.no_arith expr.conv.table
// kind: compile-error
// flags: --lib
f :: fn(p: *int) -> uint { return cast(uint, p) }
