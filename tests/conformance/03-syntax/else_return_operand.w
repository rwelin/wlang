// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> (int, Error) {
    x := g() else return 0
    return x, ok
}
