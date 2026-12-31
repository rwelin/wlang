// rules: syn.grammar.full lex.semi.insert
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> int {
    x := g()
    else { return 0 }
    return x
}
