// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    assert(x, "m", a b)
}
