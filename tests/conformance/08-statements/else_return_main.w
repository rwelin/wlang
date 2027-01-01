// rules: stmt.else.return
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> int {
    x := g() else return
    return x
}
