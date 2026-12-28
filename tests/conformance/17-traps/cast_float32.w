// rules: expr.conv.table trap.format.float
// kind: trap
main :: fn(sys: *System) -> int {
    x: f32 = 3.0e9
    y := cast(i32, x)
    return 0
}
