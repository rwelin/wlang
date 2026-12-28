// rules: type.int.trap trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x: i16 = 300
    y := x * x
    return cast(int, y)
}
