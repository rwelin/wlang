// rules: stmt.else.return
// kind: compile-error
// flags: --lib
o :: fn() -> ?int { return none }
Missing :: error "missing"
f :: fn() -> (int, Error) {
    x := o() else return
    return x, ok
}
