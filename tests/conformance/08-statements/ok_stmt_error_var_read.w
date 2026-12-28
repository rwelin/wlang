// rules: stmt.error.unread_var conf.impl.accept
// kind: check
// flags: --lib
g :: fn() -> Error { return ok }
f :: fn() -> Error {
    err := g()
    return err
}
