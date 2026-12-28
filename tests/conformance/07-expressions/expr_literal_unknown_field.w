// rules: expr.lit.struct
// kind: compile-error
// flags: --lib
S :: struct { a: int }
f :: fn() -> S { return .{ b = 1 } }
