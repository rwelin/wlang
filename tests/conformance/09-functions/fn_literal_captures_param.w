// rules: fn.literal.no_capture
// kind: compile-error
// flags: --lib
f :: fn(a: int) -> int {
    g := fn() -> int { return a }
    return g()
}
