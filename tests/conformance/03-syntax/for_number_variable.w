// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    for 1 in xs {}
}
