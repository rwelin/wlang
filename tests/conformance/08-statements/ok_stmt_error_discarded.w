// rules: stmt.assign.discard conf.impl.accept
// kind: check
// flags: --lib
g :: fn() -> Error { return ok }
h :: fn() -> (int, Error) { return 1, ok }
f :: fn() {
    _ = g()
    _, _ = h()
}
