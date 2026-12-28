// rules: type.rune.scalar trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    n := 0xD800
    r := cast(rune, n)
    return cast(int, r)
}
