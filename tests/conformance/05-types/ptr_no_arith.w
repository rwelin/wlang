// rules: type.ptr.no_arith expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(p: *int) -> *int { return p + p }
