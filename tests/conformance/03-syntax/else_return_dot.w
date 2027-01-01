// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> (int, Error) {
    x := g() else return .
    return x, ok
}
