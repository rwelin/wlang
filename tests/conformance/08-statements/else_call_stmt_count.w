// rules: stmt.else.error
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn() -> int {
    g() else { return 0 }
    return 1
}
