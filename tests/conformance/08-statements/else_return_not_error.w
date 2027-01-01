// rules: stmt.else.return
// kind: compile-error
// flags: --lib
n :: fn() -> int { return 1 }
f :: fn() -> (int, Error) {
    x := n() else return
    return x, ok
}
