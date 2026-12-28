// rules: type.int.div_min trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    a: i32 = -2147483648
    b: i32 = -1
    return cast(int, a / b)
}
