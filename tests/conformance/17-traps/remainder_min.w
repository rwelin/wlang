// rules: type.int.div_min trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x: i16 = -32768
    y: i16 = -1
    z := x % y
    return 0
}
