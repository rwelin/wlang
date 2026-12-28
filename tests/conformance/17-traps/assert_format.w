// rules: trap.format.values assert.format.count
// kind: trap
main :: fn(sys: *System) -> int {
    x := 3
    assert(x == 4 &&
           x > 1, "x is % and % and %", x, 1.5, true)
    return 0
}
