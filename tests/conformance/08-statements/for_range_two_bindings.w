// rules: stmt.for.range_types
// kind: compile-error
// flags: --lib
f :: fn() {
    for i, j in 0..3 {}
}
