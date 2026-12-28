// rules: stmt.switch.types
// kind: compile-error
// flags: --lib
f :: fn(x: f64) {
    switch x {
    else:
    }
}
