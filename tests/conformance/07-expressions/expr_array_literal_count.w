// rules: expr.lit.array decl.init.array_all
// kind: compile-error
// flags: --lib
f :: fn() -> [3]int { return .{1, 2} }
