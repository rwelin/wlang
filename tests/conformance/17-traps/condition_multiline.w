// rules: trap.report.condition
// kind: trap
main :: fn(sys: *System) -> int {
    x := 3
    assert(x ==
        4)
    return 0
}
