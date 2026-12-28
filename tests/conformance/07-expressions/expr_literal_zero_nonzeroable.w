// rules: expr.lit.empty
// kind: compile-error
// flags: --lib
S :: struct { p: *int }
f :: fn() -> S { return .{} }
