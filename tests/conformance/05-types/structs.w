// rules: type.struct.fields expr.lit.struct decl.init.struct_fields fn.param.byvalue
// kind: run
fmt :: import "std/fmt"
Point :: struct { x: int; y: int }
Rect :: struct { min: Point; max: Point; name: string }
area :: fn(r: Rect) -> int { return (r.max.x - r.min.x) * (r.max.y - r.min.y) }
grow :: fn(r: *Rect, d: int) {
    r.min.x -= d
    r.min.y -= d
    r.max.x += d
    r.max.y += d
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    r := Rect.{ min = Point.{ x = 1, y = 2 }, max = Point.{ x = 4, y = 6 }, name = "box" }
    _ = fmt.print(w, "% %\n", r.name, area(r))
    grow(&r, 1)
    _ = fmt.print(w, "% % % %\n", r.min.x, r.min.y, r.max.x, r.max.y)
    p := r.min
    p.x = 100
    _ = fmt.print(w, "% %\n", p.x, r.min.x)
    z := Point.{}
    _ = fmt.print(w, "% %\n", z.x, z.y)
    q := &r.max
    q.y = 50
    _ = fmt.print(w, "% %\n", r.max.y, area(r))
    return 0
}
