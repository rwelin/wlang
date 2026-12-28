// rules: generic.local.scope
// kind: compile-error
// flags: --lib
f :: fn(k: int) -> int {
    g :: fn(x: $T) -> int { return k }
    return g(1)
}
