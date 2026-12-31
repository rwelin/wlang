// rules: stmt.else.error
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn() -> int {
    x, err := g() else { return 0 }
    _ = err
    return x
}
