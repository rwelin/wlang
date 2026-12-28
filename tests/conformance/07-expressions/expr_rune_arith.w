// rules: expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(r: rune) -> rune { return r + 1 }
