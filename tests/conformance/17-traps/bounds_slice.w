// rules: expr.slice.trap trap.msg.table
// kind: trap
total :: fn(xs: []int) -> int {
    t := 0
    for x in xs { t += x }
    return t
}
main :: fn(sys: *System) -> int {
    xs := [3]int.{ 1, 2, 3 }
    s := xs[..]
    hi := 4
    return total(s[1..hi])
}
