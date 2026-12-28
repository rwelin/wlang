// rules: expr.select.none
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int { return x.y }
