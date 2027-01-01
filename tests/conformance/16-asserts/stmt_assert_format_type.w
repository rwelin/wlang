// rules: assert.format.types
// kind: compile-error
// flags: --lib
width :: fn(t: type) -> int {
    assert(size_of(t) > 0, "t = %", t)
    return size_of(t)
}
