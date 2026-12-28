// rules: type.int.trap trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x: i8 = -128
    y := -x
    return cast(int, y)
}
