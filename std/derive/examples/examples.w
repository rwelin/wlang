// The examples of std/derive, shown in its reference (std/STYLE.md §11).
derive :: import "std/derive"
map    :: import "std/map"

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

test "example: derive.hash" (sys: *System) {
    a := Point.{ x = 1, y = 2, name = "a" }
    assert(point_hash(0, a) == point_hash(0, Point.{ x = 1, y = 2, name = "a" }))
    // with eq, a map key
    m: map.Map(Point, int, POINT) = map.init(sys.alloc)
    defer map.release(&m)
    err := map.put(&m, a, 7)
    assert(err == ok && unwrap(map.get(&m, Point.{ x = 1, y = 2, name = "a" })) == 7)
}

// The key operations of Point, from the derived functions.
POINT :: map.KeyOps(Point).{ hash = point_hash, eq = point_eq }
