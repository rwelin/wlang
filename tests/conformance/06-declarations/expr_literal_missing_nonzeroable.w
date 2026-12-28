// rules: decl.init.struct_fields
// kind: compile-error
// flags: --lib
S :: struct { p: *int; n: int }
f :: fn() -> S { return S.{ n = 1 } }
