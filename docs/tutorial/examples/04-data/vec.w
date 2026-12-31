fmt :: import "std/fmt"

Vec2 :: struct {
    x: f64
    y: f64
}

add :: fn(a: Vec2, b: Vec2) -> Vec2 {
    return Vec2.{ x = a.x + b.x, y = a.y + b.y }
}

// Takes a pointer, so it can change the caller's value.
scale :: fn(v: *Vec2, k: f64) {
    v.x *= k            // v.x is short for v.*.x
    v.y *= k
}

main :: fn(sys: *System) -> int {
    a := Vec2.{ x = 1.0, y = 2.0 }
    b := a              // a copy
    b.x = 10.0
    c := add(a, .{ x = 0.5, y = 0.5 })   // .{…}: the type is known from the parameter
    scale(&c, 2.0)
    origin : Vec2                        // every field zero
    p := &a
    p.y = 7.0                            // writes a.y
    _ = fmt.print(sys.stdout, "a=(%, %) b=(%, %) c=(%, %) origin=(%, %)\n",
                  a.x, a.y, b.x, b.y, c.x, c.y, origin.x, origin.y)
    return 0
}
