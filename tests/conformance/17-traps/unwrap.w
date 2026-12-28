// rules: type.opt.ops trap.msg.table
// kind: trap
find :: fn(xs: []int, v: int) -> ?int {
    for x, i in xs { if x == v { return i } }
    return none
}
main :: fn(sys: *System) -> int {
    xs := [2]int.{ 1, 2 }
    return unwrap(find(xs[..], 5))
}
