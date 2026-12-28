main :: fn(sys: *System) -> int {
    a := [3]int.{ 1, 2, 3 }
    i := 4
    s := a[i..]
    return len(s)
}
