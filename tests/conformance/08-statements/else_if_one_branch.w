// rules: stmt.else.leaves stmt.term.def
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn(c: bool) -> int {
    x := g() else {
        if c { return 1 }
    }
    return x
}
