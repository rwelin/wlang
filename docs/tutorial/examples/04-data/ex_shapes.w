fmt :: import "std/fmt"

Rect :: struct { w: f64; h: f64 }

Shape :: union {
    circle: f64                       // the radius
    rect:   Rect
    point
}

area :: fn(s: Shape) -> f64 {
    switch s {
    case .circle(r): return 3.14159 * r * r
    case .rect(r):   return r.w * r.h
    case .point:     return 0.0
    }
}

main :: fn(sys: *System) -> int {
    shapes := [_]Shape.{ .circle(1.0), .rect(.{ w = 2.0, h = 3.0 }), .point }
    total := 0.0
    circles := 0
    for s in shapes {
        total += area(s)
        if s.circle != none {
            circles += 1
        }
    }
    _ = fmt.print(sys.stdout, "total area %, % circle(s)\n", total, circles)
    return 0
}
