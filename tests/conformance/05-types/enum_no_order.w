// rules: type.enum.ops expr.op.undefined
// kind: compile-error
// flags: --lib
E :: enum { a; b }
f :: fn(x: E) -> bool { return x < E.b }
