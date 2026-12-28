// rules: expr.lit.value
// kind: compile-error
// flags: --lib
S :: struct { a: int }
f :: fn() -> *S { return &S.{ a = 1 } }
