// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
f :: fn() {
    pub x := 1
}
