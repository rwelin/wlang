// rules: stmt.while.loop
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    while x { }
}
