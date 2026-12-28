// rules: assert.format.types
// kind: compile-error
// flags: --lib
S :: struct { a: int }
f :: fn(s: S) {
    assert(s.a > 0, "s = %", s)
}
