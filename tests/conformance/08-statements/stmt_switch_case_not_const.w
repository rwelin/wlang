// rules: stmt.switch.values
// kind: compile-error
// flags: --lib
f :: fn(x: int, y: int) {
    switch x {
    case y:
    else:
    }
}
