// rules: expr.lit.other
// kind: compile-error
// flags: --lib
f :: fn() -> []int { return []int.{1, 2} }
