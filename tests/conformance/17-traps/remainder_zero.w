// rules: type.int.div_zero trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    a: u8 = 10
    b: u8 = 0
    return cast(int, a % b)
}
