// rules: stmt.while.unwrap
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    while v := x {}
}
