// rules: generic.infer.expected_results generic.infer.unbound
// kind: compile-error
// flags: --lib
// A new variable of a define supplies no expected type.
pair :: fn(n: int) -> ($T, int) {
    x: T
    return x, n
}
f :: fn() -> int {
    x, n := pair(1)
    return n
}
