// rules: stmt.switch.dup
// kind: compile-error
// flags: --lib
f :: fn(x: u8) {
    switch x {
    case 1:
    case 0x01:
    else:
    }
}
