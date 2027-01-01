// rules: stmt.else.return stmt.else.error
// kind: compile-error
// flags: --lib
g :: fn() -> (int, int, Error) { return 1, 2, ok }
f :: fn() -> Error {
    x := g() else return
    _ = x
    return ok
}
