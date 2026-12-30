// rules: type.type.no_runtime
// kind: compile-error
// flags: --lib
// A type value at run time: a call whose result is of a compile-time-only
// type, outside compile-time code.
S :: struct { t: type; n: int }
make :: fn(t: type) -> S { return S.{ t = t, n = 1 } }
f :: fn() -> int { return make(int).n }
