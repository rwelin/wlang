// rules: expr.select.kinds
// kind: compile-error
// flags: --lib
S :: struct { x: int }
f :: fn(s: S) -> int { return s.y }
