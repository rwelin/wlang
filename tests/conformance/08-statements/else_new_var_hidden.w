// rules: stmt.else.scope
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn() -> int {
    x := g() else { return x }
    return x
}
