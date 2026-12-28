// rules: fn.literal.scope conf.impl.accept
// kind: check
// flags: --lib
f :: fn() -> int {
    K :: 3
    g :: fn() -> int { return K }
    return g()
}
