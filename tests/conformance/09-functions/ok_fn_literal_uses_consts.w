// rules: fn.literal.scope conf.impl.accept
// kind: check
// flags: --lib
K :: 10
f :: fn() -> int {
    L :: 5
    g := fn(x: int) -> int { return x + K + L }
    return g(1)
}
