// rules: assert.eval trap.report.format trap.report.condition
// kind: trap
main :: fn(sys: *System) -> int {
    x := 2
    assert(x + x == 5)
    return 0
}
