// The tests of std/map.
testing :: import "std/testing"

test "int keys" (sys: *System) {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)
    m: Map(int, int, INT) = init(&a)
    for i in 0..1000 {
        err := put(&m, i * 7, i)
        assert(err == ok)
    }
    assert(count(&m) == 1000 && unwrap(get(&m, 700)) == 100 && get(&m, 701) == none)
    for i in 0..500 {
        was := remove(&m, i * 14)
        assert(was)
    }
    again := remove(&m, 14)
    assert(count(&m) == 500 && !has(&m, 14) && has(&m, 7) && !again)
    for i in 0..1000 { assert(has(&m, i * 7) == (i % 2 == 1)) }
    ks, err := keys(&m, &a)
    assert(err == ok && len(ks) == 500)
    mem.free_slice(&a, ks)
    release(&m)
    assert(mem.live_blocks(&tr) == 0)
}

test "string keys" (sys: *System) {
    m: Map(string, f64, STRING) = init(sys.alloc)
    defer release(&m)
    e1 := put(&m, "pi", 3.14)
    e2 := put(&m, "e", 2.72)
    e3 := put(&m, "pi", 3.14159)
    assert(e1 == ok && e2 == ok && e3 == ok)
    assert(count(&m) == 2 && unwrap(get(&m, "pi")) == 3.14159 && get(&m, "tau") == none)
}

test "the hashes with seed 0 are the plain ones" {
    assert(hash_string(0, "") == 0xcbf29ce484222325 && hash_string(0, "a") == 0xaf63dc4c8601ec8c)
    assert(hash_string(1, "a") != hash_string(0, "a") && hash_int(0, 5) == hash_u64(0, 5))
}

// Points compared by value: a key type without ==.
Point :: struct { x: int; y: int }
hash_point :: fn(seed: u64, p: Point) -> u64 { return hash_int(hash_int(seed, p.x), p.y) }
eq_point :: fn(a: Point, b: Point) -> bool { return a.x == b.x && a.y == b.y }
POINT :: KeyOps(Point).{ hash = hash_point, eq = eq_point }

test "a struct key, a seed, iteration, get_ptr, reserve and clear" (sys: *System) {
    m: Map(Point, int, POINT) = init_seeded(sys.alloc, 12345)
    defer release(&m)
    err := reserve(&m, 100)
    n := len(m.keys)
    for i in 0..100 {
        if err == ok { err = put(&m, Point.{ x = i, y = -i }, i) }
    }
    assert(err == ok && len(m.keys) == n && count(&m) == 100)
    if p := get_ptr(&m, Point.{ x = 3, y = -3 }) { p.* += 1000 }
    missing := get_ptr(&m, Point.{ x = 3, y = 3 })
    assert(unwrap(get(&m, Point.{ x = 3, y = -3 })) == 1003 && missing == none)
    sum := 0
    seen := 0
    it := iter(&m)
    while e := next(&it) {
        assert(e.key.x == -e.key.y)
        sum += e.value
        seen += 1
    }
    assert(seen == 100 && sum == 4950 + 1000)
    clear(&m)
    assert(count(&m) == 0 && !has(&m, Point.{ x = 3, y = -3 }) && len(m.keys) == n)
    it2 := iter(&m)
    e := next(&it2)
    assert(e == none)
}

test "put leaves the map unchanged when it runs out of memory" (sys: *System) {
    for fail in 0..3 {
        f := testing.failing(sys.alloc, 3 + fail)
        a := testing.failing_allocator(&f)
        m: Map(int, int, INT) = init(&a)
        err := ok
        i := 0
        while err == ok {
            err = put(&m, i, i)
            i += 1
        }
        assert(err == testing.OutOfMemory && count(&m) == i - 1 && count(&m) == 6)
        for k in 0..count(&m) { assert(unwrap(get(&m, k)) == k) }
        release(&m)
    }
}
