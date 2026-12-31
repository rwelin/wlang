// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn(n: int) -> int {
    switch n {
    case 1: x := g() else: return 2
    }
    return 0
}
