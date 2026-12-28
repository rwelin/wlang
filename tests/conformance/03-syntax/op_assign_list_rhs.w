// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    a += 1, 2
}
