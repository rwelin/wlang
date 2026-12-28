// rules: expr.conv.table trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    z := 0.0
    nan := z / z
    return cast(int, nan)
}
