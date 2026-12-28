// rules: stmt.expr.call conf.impl.accept
// kind: check
// flags: --lib
g :: fn() -> int { return 1 }
f :: fn() { g() }
