// rules: expr.place.assign fn.param.immutable
// kind: compile-error
// flags: --lib
f :: fn(x: int) { x = 3 }
