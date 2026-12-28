// rules: ct.materialise.ok type.fn.value type.any.eq stmt.switch.exhaustive std.fmt.write_any
// kind: run
fmt :: import "std/fmt"
Shape :: union { circle: Circle; square: int; none_shape }
Circle :: struct { r: int; label: string }
Op :: struct { name: string; f: fn(a: int, b: int) -> int }
add :: fn(a: int, b: int) -> int { return a + b }
sub :: fn(a: int, b: int) -> int { return a - b }
OPS :: [2]Op.{ Op.{ name = "add", f = add }, Op.{ name = "sub", f = sub } }
GREETING :: "hello"
LIMITS :: [3]int.{ 10, 20, 30 }
ORIGIN :: Circle.{ r = 1, label = "unit" }
area :: fn(s: Shape) -> int {
    switch s {
    case .circle(c): return 3 * c.r * c.r
    case .square(n): return n * n
    case .none_shape: return 0
    }
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    shapes := [3]Shape.{ Shape.circle(Circle.{ r = 2, label = "c" }), Shape.square(3), Shape.none_shape }
    for s in shapes { _ = fmt.print(w, "% ", area(s)) }
    _ = fmt.print(w, "\n")
    for op in OPS { _ = fmt.print(w, "% %\n", op.name, op.f(7, 2)) }
    o := OPS[1]
    _ = fmt.print(w, "% %\n", o.f == sub, o.f == add)
    i := 2
    _ = fmt.print(w, "% % % %\n", GREETING, LIMITS[i], ORIGIN.label, len(GREETING))
    k: i16 = -300
    u: u16 = 65000
    _ = fmt.print(w, "% % % %\n", k / 7, u / 7, cast(i32, k) * 1000, cast(u32, u) + 1000)
    _ = fmt.print(w, "% %\n", k < 0, u > 60000)
    r := 'a'
    r2 := cast(rune, cast(int, r) + 2)
    _ = fmt.print(w, "% %\n", r2, cast(int, r2))
    f: f32 = 0.1
    g: f32 = 0.2
    _ = fmt.print(w, "% %\n", f + g == 0.3, cast(f64, f) + cast(f64, g))
    big := cast(f64, 9007199254740993)
    _ = fmt.print(w, "% %\n", big, cast(i64, big))
    sw := 'x'
    switch sw {
    case 'a', 'b': _ = fmt.print(w, "ab\n")
    case 'x': _ = fmt.print(w, "x\n")
    else: _ = fmt.print(w, "other\n")
    }
    flag := false
    switch flag {
    case true: _ = fmt.print(w, "yes\n")
    case false: _ = fmt.print(w, "no\n")
    }
    x := 1
    y := 2
    a1 := to_any(&x)
    a2 := to_any(&x)
    a3 := to_any(&y)
    _ = fmt.print(w, "% %\n", a1 == a2, a1 == a3)
    c := Circle.{ r = 5, label = "five" }
    _ = fmt.print(w, "% %\n", c, OPS[0].name)
    return 0
}
