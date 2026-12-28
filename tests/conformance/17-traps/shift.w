// rules: type.int.shift trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x: u32 = 1
    n := 32
    return cast(int, x << n)
}
