// rules: ct.trap.stmt ct.trap.dep
// kind: trap
// An instantiation first checked in a type position reports its run-time
// trap statements in source order, as when first checked in ordinary code.
pair :: fn(x: int, y: int) -> int { return x + y }
h :: fn($T: type, d: bool, i: int) -> int {
    a := [2]int.{ 1, 2 }
    if d { return pair(a[i], field_info(T, 0).offset) }
    return 4
}
main :: fn(sys: *System) -> int {
    b: [h(int, false, 0)]int
    k := 5
    return h(int, k > 0, k) + len(b)
}
