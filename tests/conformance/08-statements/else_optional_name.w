// rules: stmt.else.optional
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn() -> int {
    x := o() else none_ { return 0 }
    return x
}
