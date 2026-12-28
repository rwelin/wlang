// rules: expr.conv.table trap.format.float
// kind: trap
main :: fn(sys: *System) -> int {
    f := 1.0e19
    return cast(int, f)
}
