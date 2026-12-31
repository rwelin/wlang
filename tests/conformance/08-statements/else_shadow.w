// rules: stmt.else.scope decl.shadow.local
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn() -> Error {
    err := h()
    x := g() else err { return err }
    _ = x
    return err
}
