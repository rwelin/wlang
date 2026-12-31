// rules: stmt.else.must_use stmt.error.unread_var
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn() -> int {
    x := g() else err { return 0 }
    return x
}
