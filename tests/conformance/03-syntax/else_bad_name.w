// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> int {
    x := g() else if true { return 0 }
    return x
}
