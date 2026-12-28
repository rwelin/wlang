// rules: assert.format.count trap.format.values trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    x := 7
    name := "seven"
    assert(x < 5, "x is % (%), limit %", x, name, 5)
    return 0
}
