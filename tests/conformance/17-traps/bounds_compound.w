// rules: stmt.assign.compound trap.loc.rules
// kind: trap
main :: fn(sys: *System) -> int {
    a := [2]int.{ 0, 0 }
    i := 2
    a[i] += 5
    return 0
}
