// rules: type.opt.ops expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: ?int) -> ?int { return a + a }
