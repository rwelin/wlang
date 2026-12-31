// rules: syn.else.shape syn.grammar.full
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> int {
    x := 1
    x += 1 else { return 0 }
    return x
}
