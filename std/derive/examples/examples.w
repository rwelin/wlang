// The examples of std/derive, shown in its reference (std/STYLE.md §11).
derive :: import "std/derive"

Point :: struct { x: int; y: int; name: string }
@derive.eq(Point, point_eq)
@derive.hash(Point, point_hash)

test "example: derive.eq" {
    a := Point.{ x = 1, y = 2, name = "a" }
    b := a
    assert(point_eq(a, b))
    b.y = 3
    assert(!point_eq(a, b))
}

test "example: derive.hash" {
    a := Point.{ x = 1, y = 2, name = "a" }
    assert(point_hash(a) == point_hash(Point.{ x = 1, y = 2, name = "a" }))
}
