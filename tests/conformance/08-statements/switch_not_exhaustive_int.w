// rules: stmt.switch.exhaustive
// kind: compile-error
// flags: --lib
f :: fn(x: u8) -> int {
    switch x {
    case 0: return 0
    }
    return 1
}
