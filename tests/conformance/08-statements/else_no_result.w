// rules: stmt.else.optional
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
k :: fn() {}
f :: fn() -> int {
    k() else { return 0 }
    return 1
}
