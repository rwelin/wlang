// rules: type.int.trap trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x := -9223372036854775807 - 1
    return abs(x)
}
