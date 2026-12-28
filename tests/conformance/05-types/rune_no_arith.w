// rules: type.rune.ops expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(r: rune) -> rune { return r + 'x' }
