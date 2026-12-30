// rules: type.type.no_runtime ct.only.types
// kind: compile-error
// flags: --lib
// A struct with a field of type `type` is compile-time-only: declaring it
// is valid, a run-time variable of it is not.
S :: struct { t: type }
get :: fn(s: S) -> type { return s.t }
f :: fn() { s := S.{ t = int } }
