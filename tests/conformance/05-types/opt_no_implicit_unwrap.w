// rules: type.opt.ops expr.assignable
// kind: compile-error
// flags: --lib
f :: fn(a: ?int) -> int { return a }
