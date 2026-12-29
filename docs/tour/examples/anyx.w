fmt :: import "std/fmt"

Point :: struct { x: int; y: int }

describe :: fn(a: any) -> string {
    switch a {
    case int(n):
        if n < 0 { return "a negative int" }
        return "an int"
    case string: return "a string"
    case Point:  return "a point"
    else:        return any_type_name(a)
    }
}

main :: fn(sys: *System) -> int {
    p := Point.{ x = 1, y = 2 }
    n := -5
    flag := true
    items := [_]any.{ to_any(&n), to_any(&p), to_any(&flag) }
    for a in items {
        _ = fmt.print(sys.stdout, "%\n", describe(a))
    }
    q := from_any(Point, items[1])         // a checked *Point
    _ = fmt.print(sys.stdout, "q.y = %, p prints as %\n", q.y, p)
    return 0
}
