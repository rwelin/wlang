// rules: generic.infer.expected generic.infer.unbound
// kind: compile-error
// flags: --lib
zero :: fn() -> $T {
    x: T
    return x
}
f :: fn() -> int {
    x := zero()
    return x
}
