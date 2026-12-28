// rules: expr.conv.table trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x := -1
    return cast(int, cast(u64, x))
}
