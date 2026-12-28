// rules: type.slice.no_eq expr.op.undefined
// kind: compile-error
// flags: --lib
f :: fn(a: []int, b: []int) -> bool { return a == b }
