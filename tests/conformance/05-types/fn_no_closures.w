// rules: type.fn.no_closures fn.literal.no_capture
// kind: compile-error
// flags: --lib
f :: fn(n: int) -> int {
    g := fn(x: int) -> int { return x + n }
    return g(1)
}
