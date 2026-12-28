// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
g :: fn(p: *int) -> int {
    p.* = 1
    return 1
}
f :: fn(p: *int) {
    #count "c", g(p)
}
