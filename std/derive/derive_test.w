Kind :: enum { a; b }
Inner :: struct { k: Kind; ok: bool }
Point :: struct {
    x: int
    name: string
    tags: [2]u8
    inner: Inner
    next: ?Inner
    big: u64
}
@eq(Point, point_eq)
@hash(Point, point_hash)

p0 :: fn() -> Point {
    return Point.{ x = 1, name = "p", tags = [2]u8.{ 1, 2 }, inner = Inner.{ k = .b, ok = true }, big = 0xFFFF_FFFF_FFFF_FFFF }
}

test "eq" {
    p := p0()
    q := p0()
    assert(point_eq(p, q))
    q.tags[1] = 3
    assert(!point_eq(p, q))
    q = p0()
    q.next = Inner.{ k = .a }
    assert(!point_eq(p, q))
    p.next = Inner.{ k = .a }
    assert(point_eq(p, q))
    q.name = "q"
    assert(!point_eq(p, q))
}

test "hash" {
    p := p0()
    q := p0()
    assert(point_hash(0, p) == point_hash(0, q))
    assert(point_hash(1, p) == point_hash(1, q) && point_hash(1, p) != point_hash(0, p))
    q.inner.k = .a
    assert(point_hash(0, p) != point_hash(0, q))
    q = p0()
    q.next = Inner.{}
    assert(point_hash(0, p) != point_hash(0, q))
}
