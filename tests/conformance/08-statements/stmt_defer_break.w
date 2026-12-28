// rules: stmt.break.defer
// kind: compile-error
// flags: --lib
f :: fn() {
    for i in 0..3 {
        defer { break }
    }
}
