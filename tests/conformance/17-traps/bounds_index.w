// rules: expr.index.trap trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    xs := [3]int.{ 1, 2, 3 }
    i := 3
    return xs[i]
}
