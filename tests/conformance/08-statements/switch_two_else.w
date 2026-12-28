// rules: stmt.switch.one_else
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    switch x {
    case 1:
    else:
    else:
    }
}
