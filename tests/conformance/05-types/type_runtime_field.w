// rules: type.type.no_runtime
// kind: compile-error
// flags: --lib
S :: struct { t: type }
f :: fn() -> S { return S.{} }
