// rules: expr.place.assign
// kind: compile-error
// flags: --lib
K :: 1
f :: fn() { K = 2 }
