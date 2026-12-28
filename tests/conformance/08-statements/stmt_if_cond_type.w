// rules: stmt.if.bool
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    if x { }
}
