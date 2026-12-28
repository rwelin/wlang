// rules: expr.select.kinds
// kind: compile-error
// flags: --lib
E :: enum { a; b }
x :: E.c
