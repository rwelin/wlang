// rules: stmt.for.ref
// kind: compile-error
// flags: --lib
f :: fn(s: string) {
    for &c in s { }
}
