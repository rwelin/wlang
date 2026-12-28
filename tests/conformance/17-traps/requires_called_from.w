// rules: trap.report.called_from trap.report.at
// kind: trap
g :: fn(x: int) requires x != 3 {}
h :: fn(x: int) { g(x) }
main :: fn(sys: *System) -> int {
    h(3)
    return 0
}
