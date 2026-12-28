// rules: expr.conv.table type.int.trap
// kind: trap
main :: fn(sys: *System) -> int {
    x := 300
    b := cast(u8, x)
    return cast(int, b)
}
