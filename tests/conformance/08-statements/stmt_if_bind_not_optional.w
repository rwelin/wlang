// rules: stmt.if.unwrap
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    if v := x { _ = v }
}
