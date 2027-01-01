// rules: generic.infer.expected_results expr.assignable
// kind: compile-error
// flags: --lib
// Once the first position binds T, the second result is checked against
// its position as usual.
two :: fn() -> ($T, $T) {
    a: T
    return a, a
}
f :: fn() -> int {
    a := 0
    s := ""
    a, s = two()
    return a
}
