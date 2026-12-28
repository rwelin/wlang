// rules: expr.slice.types expr.slice.trap trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    a := [3]int.{ 1, 2, 3 }
    i := 4
    s := a[i..]
    return len(s)
}
