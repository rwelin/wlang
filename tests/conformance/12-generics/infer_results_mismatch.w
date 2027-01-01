// rules: generic.infer.expected_results generic.infer.unbound
// kind: compile-error
// flags: --lib
// The match binds all or nothing: the second result's expected type does
// not match its pattern, so T stays unbound although the first matched.
two :: fn() -> ($T, [2]$U) {
    a: T
    b: [2]U
    return a, b
}
f :: fn() -> int {
    a := 0
    b: []bool
    a, b = two()
    return a
}
