// rules: type.array.value type.array.len expr.slice.types expr.slice.result stmt.for.forms stmt.for.ref type.ptr.autoderef expr.index.place
// kind: run
fmt :: import "std/fmt"
sum :: fn(xs: []int) -> int {
    t := 0
    for x in xs { t += x }
    return t
}
fill :: fn(a: *[4]int, v: int) {
    for i in 0..4 { a[i] = v + i }
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    a := [4]int.{ 1, 2, 3, 4 }
    _ = fmt.print(w, "% % %\n", a[0], a[3], len(a))
    b := a
    b[0] = 99
    _ = fmt.print(w, "% %\n", a[0], b[0])
    _ = fmt.print(w, "% %\n", sum(a[..]), sum(a[1..3]))
    fill(&a, 10)
    _ = fmt.print(w, "% % % %\n", a[0], a[1], a[2], a[3])
    for &e in a { e.* *= 2 }
    for x, i in a { _ = fmt.print(w, "%:% ", i, x) }
    _ = fmt.print(w, "\n")
    grid: [3][3]int
    for i in 0..3 {
        for j in 0..3 { grid[i][j] = i * 3 + j }
    }
    _ = fmt.print(w, "% % %\n", grid[0][0], grid[1][2], grid[2][2])
    s := a[1..]
    s[0] = -1
    _ = fmt.print(w, "% % %\n", a[1], len(s), s[len(s) - 1])
    e := s[1..1]
    _ = fmt.print(w, "%\n", len(e))
    return 0
}
