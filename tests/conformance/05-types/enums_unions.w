// rules: type.enum.backing type.enum.values type.enum.select type.union.construct type.union.inspect stmt.switch.union stmt.switch.exhaustive expr.implicit.expected
// kind: run
fmt :: import "std/fmt"
Color :: enum { red; green; blue }
Level :: enum u8 { low = 1; high = 200 }
Shape :: union {
    circle: f64
    square: int
    empty
}
describe :: fn(s: Shape) -> string {
    switch s {
    case .circle(r):
        if r > 1.0 { return "big circle" }
        return "circle"
    case .square(n):
        if n == 0 { return "dot" }
        return "square"
    case .empty:
        return "empty"
    }
}
name :: fn(c: Color) -> string {
    switch c {
    case .red: return "red"
    case .green, .blue: return "cool"
    }
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    c := Color.green
    _ = fmt.print(w, "% % %\n", name(.red), name(c), name(Color.blue))
    _ = fmt.print(w, "% %\n", cast(int, Level.high), cast(int, Color.blue))
    l := cast(Level, 1)
    if l == .low { _ = fmt.print(w, "low\n") }
    s := Shape.circle(2.5)
    _ = fmt.print(w, "%\n", describe(s))
    s = Shape.square(0)
    _ = fmt.print(w, "% %\n", describe(s), describe(Shape.empty))
    if v := s.square { _ = fmt.print(w, "square payload %\n", v) }
    if v := s.circle { _ = fmt.print(w, "bad %\n", v) } else { _ = fmt.print(w, "not a circle\n") }
    p := &s
    switch p {
    case .square(n): _ = fmt.print(w, "via pointer %\n", n)
    else: _ = fmt.print(w, "other\n")
    }
    return 0
}
