// rules: stmt.else.optional
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
o :: fn() -> ?int { return none }
f :: fn(n: int) -> int {
    x := n + 1 else { return 0 }
    return x
}
