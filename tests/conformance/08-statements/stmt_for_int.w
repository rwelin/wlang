// rules: stmt.for.seq_types
// kind: compile-error
// flags: --lib
f :: fn(n: int) {
    for i in n { }
}
