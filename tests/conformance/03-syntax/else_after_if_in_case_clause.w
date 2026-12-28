// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    switch x { case 1: if a {} else: g() }
}
