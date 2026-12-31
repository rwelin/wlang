// rules: generic.infer.expected generic.infer.pattern
// kind: compile-error
// flags: --lib
bad :: fn() -> [1 + $N]int {
    r: [1 + N]int
    return r
}
