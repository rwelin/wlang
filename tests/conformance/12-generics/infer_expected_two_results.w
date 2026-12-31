// rules: generic.infer.expected
// kind: compile-error
// flags: --lib
two :: fn() -> ($T, int) {
    x: T
    return x, 1
}
