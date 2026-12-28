// rules: type.int.div_zero trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    a := 10
    b := 0
    return a / b
}
