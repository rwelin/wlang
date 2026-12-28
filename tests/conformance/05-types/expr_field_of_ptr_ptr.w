// rules: type.ptr.autoderef
// kind: compile-error
// flags: --lib
S :: struct { x: int }
f :: fn(s: **S) -> int { return s.x }
