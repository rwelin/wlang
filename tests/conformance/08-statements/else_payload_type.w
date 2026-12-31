// rules: stmt.else.optional expr.assignable
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn() -> u8 {
    v: u8 = 0
    v = o() else { return 0 }
    return v
}
