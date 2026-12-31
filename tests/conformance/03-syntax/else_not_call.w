// rules: syn.else.shape syn.simple.shape
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> int {
    (g()) else { return 0 }
    return 1
}
