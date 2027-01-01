// rules: stmt.else.return stmt.defer.no_return
// kind: compile-error
// flags: --lib
g :: fn() -> Error { return ok }
f :: fn() -> Error {
    defer { g() else return }
    return ok
}
