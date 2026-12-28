// rules: type.int.shift trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x := 1
    n := -1
    return x >> n
}
