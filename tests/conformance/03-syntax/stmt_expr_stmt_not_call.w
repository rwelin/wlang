// rules: syn.simple.shape stmt.expr.call
// kind: compile-error
// flags: --lib
f :: fn(x: int) { x + 1 }
