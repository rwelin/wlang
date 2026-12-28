// rules: mem.check.elem expr.index.trap
// kind: trap
main :: fn(sys: *System) -> int {
    xs := [3]int.{ 1, 2, 3 }
    s := xs[..]
    i := -1
    return s[i]
}
