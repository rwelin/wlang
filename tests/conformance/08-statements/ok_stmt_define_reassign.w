// rules: stmt.define.reuse conf.impl.accept
// kind: check
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> Error {
    a, err := g()
    if err != ok { return err }
    b, err := g()
    if err != ok { return err }
    _ = a + b
    return ok
}
