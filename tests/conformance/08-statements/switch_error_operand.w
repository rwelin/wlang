// rules: stmt.switch.error_operand stmt.term.missing
// kind: compile-error
// flags: --lib
// after an error in the operand the switch counts as exhaustive: no E0513,
// and its cases are not checked against the operand
f :: fn() -> int {
    switch nope {
    case 1: return 1
    }
}
g :: fn(x: string) -> int {
    switch x + 1 {
    case "a": return 1
    case "a": return 2
    }
}
