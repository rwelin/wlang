// rules: generic.local.scope
// kind: compile-error
// flags: --lib
// even a block-scope constant of the enclosing function is out of reach,
// although a module-scope K exists
K :: 1
f :: fn() -> int {
    K :: 2
    g :: fn(x: $T) -> int { return K }
    return g(1)
}
