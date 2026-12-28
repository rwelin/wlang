// rules: decl.const.value expr.call.results
// kind: compile-error
// flags: --lib
g :: fn() {}
A :: g()
