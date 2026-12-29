main :: fn(sys: *System) -> int {
    xs := [_]int.{ 1, 2, 3 }
    i := len(sys.args) + 2          // 3 at run time
    return xs[i]
}
