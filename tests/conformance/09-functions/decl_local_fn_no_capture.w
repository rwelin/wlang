// rules: fn.literal.no_capture
// kind: compile-error
// flags: --lib
f :: fn() -> int {
    x := 3
    g :: fn() -> int { return x }
    return g()
}
