// rules: stmt.for.ref
// kind: compile-error
// flags: --lib
f :: fn(a: [3]int) {
    for &e in a { }
}
