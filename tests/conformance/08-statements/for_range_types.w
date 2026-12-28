// rules: stmt.for.range_types
// kind: compile-error
// flags: --lib
f :: fn(a: u8, b: i32) {
    for i in a..b {}
}
