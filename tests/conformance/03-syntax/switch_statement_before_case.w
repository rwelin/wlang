// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    switch x { f() }
}
