// rules: expr.place.def stmt.assign.order type.array.value type.ptr.eq stmt.for.forms
// kind: run
fmt :: import "std/fmt"
Point :: struct { x: int; y: int }
Poly :: struct { pts: [3]Point; name: string; tag: ?int }
Box :: struct { inner: Poly; count: int }
bump_all :: fn(ps: []Point) {
    for &p in ps { p.x += 100 }
}
total :: fn(pa: *[3]Point) -> int {
    t := 0
    for p in pa { t += p.x + p.y }
    return t
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    b: Box
    b.inner.name = "tri"
    for i in 0..3 {
        b.inner.pts[i].x = i
        b.inner.pts[i].y = i * 10
    }
    b.inner.pts[1].y += 5
    b.count = len(b.inner.pts)
    _ = fmt.print(w, "% % % %\n", b.inner.name, b.inner.pts[1].y, b.count, total(&b.inner.pts))
    bump_all(b.inner.pts[..])
    _ = fmt.print(w, "% %\n", b.inner.pts[0].x, b.inner.pts[2].x)
    copy := b
    copy.inner.pts[0].x = -1
    _ = fmt.print(w, "% %\n", b.inner.pts[0].x, copy.inner.pts[0].x)
    _ = fmt.print(w, "%\n", b.inner.tag == none)
    b.inner.tag = 9
    if t := b.inner.tag { _ = fmt.print(w, "tag %\n", t) }
    arr := [4]int.{ 4, 3, 2, 1 }
    i := 0
    j := 3
    arr[i], arr[j] = arr[j], arr[i]
    _ = fmt.print(w, "% % % %\n", arr[0], arr[1], arr[2], arr[3])
    pts := [2]Point.{ Point.{ x = 1, y = 2 }, Point.{ x = 3, y = 4 } }
    p := &pts[1]
    p.y = 40
    q := &pts[1]
    _ = fmt.print(w, "% % %\n", pts[1].y, p == q, p == &pts[0])
    for x in [3]int.{ 7, 8, 9 } { _ = fmt.print(w, "%", x) }
    _ = fmt.print(w, "\n")
    for _, k in "añb" { _ = fmt.print(w, "%", k) }
    _ = fmt.print(w, "\n")
    m: [2][2]int
    m[1][0] = 5
    row := m[1]
    _ = fmt.print(w, "% %\n", row[0], m[0][0])
    return 0
}
