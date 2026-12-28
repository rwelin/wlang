// rules: expr.slice.types
// kind: compile-error
// flags: --lib
f :: fn() -> []int { return [2]int.{1, 2}[0..1] }
