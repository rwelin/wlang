// rules: decl.const.value expr.call.results
// kind: compile-error
// flags: --lib
g :: fn() -> (int, int) { return 1, 2 }
A :: g()
