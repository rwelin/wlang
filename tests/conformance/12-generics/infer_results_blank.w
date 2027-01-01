// rules: generic.infer.expected_results generic.infer.unbound
// kind: compile-error
// flags: --lib
// `_` supplies no expected type.
pair :: fn(n: int) -> ($T, int) {
    x: T
    return x, n
}
f :: fn() -> int {
    n := 0
    _, n = pair(1)
    return n
}
