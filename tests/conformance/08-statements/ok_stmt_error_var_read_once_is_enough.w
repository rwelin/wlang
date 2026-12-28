// rules: stmt.error.unread_var conf.impl.accept
// kind: check
// flags: --lib
g :: fn() -> Error { return ok }
f :: fn() {
    err := g()
    if err != ok { return }
    err = g()
}
