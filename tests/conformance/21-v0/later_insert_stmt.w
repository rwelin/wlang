// rules: v0.later.report syn.simple.shape
// kind: compile-error
// flags: --lib
// #insert in statement position is an expression statement.
f :: fn() {
    #insert STMTS
}
