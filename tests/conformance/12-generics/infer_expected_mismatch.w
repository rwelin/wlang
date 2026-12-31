// rules: generic.infer.expected generic.infer.unbound
// kind: compile-error
// flags: --lib
sized :: fn() -> [2]$T {
    r: [2]T
    return r
}
f :: fn() -> int {
    x: []int = sized()
    return len(x)
}
