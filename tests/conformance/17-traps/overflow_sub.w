// rules: type.int.trap trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x: u32 = 3
    y := x - 4
    return cast(int, y)
}
