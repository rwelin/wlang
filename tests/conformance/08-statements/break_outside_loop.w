// rules: stmt.break.target
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    switch x {
    case 1: break
    else:
    }
}
