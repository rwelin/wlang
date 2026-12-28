// rules: stmt.switch.exhaustive
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    switch x {
    case 1:
    case 2:
    }
}
