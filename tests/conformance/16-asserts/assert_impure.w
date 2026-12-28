// rules: assert.pure fn.contract.pure
// kind: compile-error
// flags: --lib
bump :: fn(p: *int) -> bool {
    p.* += 1
    return true
}
f :: fn(x: int) {
    y := x
    assert(bump(&y))
}
