// The examples of std/map, shown in its reference (std/STYLE.md §11).
map :: import "std/map"

test "example: map" (sys: *System) {
    ages: map.Map(string, int, map.STRING) = map.init(sys.alloc)
    defer map.release(&ages)
    err := map.put(&ages, "ada", 36)
    if err == ok { err = map.put(&ages, "alan", 41) }
    assert(err == ok)
    if age := map.get(&ages, "ada") {
        assert(age == 36)
    }
    assert(map.count(&ages) == 2 && !map.has(&ages, "grace"))
}

// A key type with its own hash and equality.
Point :: struct { x: int; y: int }
hash_point :: fn(seed: u64, p: Point) -> u64 { return map.hash_int(map.hash_int(seed, p.x), p.y) }
eq_point :: fn(a: Point, b: Point) -> bool { return a.x == b.x && a.y == b.y }
POINT :: map.KeyOps(Point).{ hash = hash_point, eq = eq_point }

test "example: map.KeyOps" (sys: *System) {
    m: map.Map(Point, string, POINT) = map.init(sys.alloc)
    defer map.release(&m)
    err := map.put(&m, Point.{ x = 1, y = 2 }, "here")
    assert(err == ok && map.has(&m, Point.{ x = 1, y = 2 }))
}

test "example: map.iter" (sys: *System) {
    m: map.Map(int, int, map.INT) = map.init(sys.alloc)
    defer map.release(&m)
    for i in 0..10 {
        err := map.put(&m, i, i * i)
        assert(err == ok)
    }
    sum := 0
    it := map.iter(&m)
    while e := map.next(&it) { sum += e.value }
    assert(sum == 285)
}

test "example: map.get_ptr" (sys: *System) {
    counts: map.Map(string, int, map.STRING) = map.init(sys.alloc)
    defer map.release(&counts)
    words := [4]string.{ "a", "b", "a", "a" }
    for w in words {
        if n := map.get_ptr(&counts, w) {
            n.* += 1
        } else {
            err := map.put(&counts, w, 1)
            assert(err == ok)
        }
    }
    assert(unwrap(map.get(&counts, "a")) == 3)
}
