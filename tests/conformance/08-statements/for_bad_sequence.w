// rules: stmt.for.seq_types
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    for i in x {}
}
