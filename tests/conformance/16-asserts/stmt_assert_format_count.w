// rules: assert.format.count
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    assert(x > 0, "x = % %", x)
}
