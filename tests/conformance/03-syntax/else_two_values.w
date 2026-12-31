// rules: syn.else.shape
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> int {
    x, y := g(), 2 else { return 0 }
    return x + y
}
