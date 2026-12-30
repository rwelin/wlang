// The tests of std/map.

test "int keys" (sys: *System) {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)
    m := init(int, int, hash_int, &a)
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
    m := init(string, f64, hash_string, sys.alloc)
    defer release(&m)
    e1 := put(&m, "pi", 3.14)
    e2 := put(&m, "e", 2.72)
    e3 := put(&m, "pi", 3.14159)
    assert(e1 == ok && e2 == ok && e3 == ok)
    assert(count(&m) == 2 && unwrap(get(&m, "pi")) == 3.14159 && get(&m, "tau") == none)
}
