// rules: decl.unique.params fn.param.names
// kind: compile-error
// flags: --lib
f :: fn(a: int, a: int) {}
