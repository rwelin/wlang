fmt :: import "std/fmt"

Vec2 :: struct { pub x: f64; pub y: f64 }

Shape :: union {
    circle: f64              // radius
    rect:   Vec2             // width, height
    empty
}

area :: fn(s: Shape) -> f64 {
    switch s {
    case .circle(r): return 3.0 * r * r
    case .rect(v):   return v.x * v.y
    case .empty:     return 0.0
    }
}

find :: fn(xs: []int, want: int) -> ?int {
    for x, i in xs {
        if x == want { return i }
    }
    return none
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    v := Vec2.{ x = 3.0, y = 4.0 }
    shapes := [_]Shape.{ .circle(1.0), .rect(v), .empty }
    for s in shapes {
        _ = fmt.print(out, "area %\n", area(s))
    }
    arr := [5]int.{ 10, 20, 30, 40, 50 }
    mid := arr[1..4]                       // a slice viewing the array
    mid[0] = 21                            // writes through to arr
    _ = fmt.print(out, "arr[1] = %, len(mid) = %\n", arr[1], len(mid))
    if i := find(arr[..], 40) {
        _ = fmt.print(out, "found at %\n", i)
    }
    if find(arr[..], 99) == none {
        _ = fmt.print(out, "99 is absent\n")
    }
    s := "naïve"
    _ = fmt.print(out, "% has % bytes, s[0..2] = %\n", s, len(s), s[0..2])
    return 0
}
