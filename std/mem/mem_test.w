// The tests of std/mem.

test "make, grow and free through a tracking allocator" (sys: *System) {
    tr := tracking(sys.alloc)
    a := tracking_allocator(&tr)
    xs: []int
    xs, err := make(&a, 4)
    assert(err == ok && len(xs) == 4 && xs[3] == 0)
    assert(live_blocks(&tr) == 1 && live_bytes(&tr) >= 32)
    ys, e2 := grow(&a, xs, 6, 9)
    assert(e2 == ok && len(ys) == 6 && ys[5] == 9 && live_blocks(&tr) == 1)
    p, e3 := new(&a, 7)
    assert(e3 == ok && p.* == 7 && live_blocks(&tr) == 2)
    free(&a, p)
    zs, e4 := make_fill(&a, 3, "z")
    assert(e4 == ok && zs[2] == "z")
    copy(ys, xs[..0])
    free_slice(&a, zs)
    free_slice(&a, ys)
    assert(live_blocks(&tr) == 0 && live_bytes(&tr) == 0)
}

test "arena" (sys: *System) {
    ar := arena(sys.alloc, 256)
    a := arena_allocator(&ar)
    for i in 0..100 {
        p, err := new(&a, i)
        assert(err == ok && p.* == i)
    }
    arena_release(&ar)
}

test "arena grows the last block in place" (sys: *System) {
    ar := arena(sys.alloc, 4096)
    a := arena_allocator(&ar)
    s: []u32
    s, err := make(&a, 4)
    assert(err == ok)
    for i in 0..4 { s[i] = cast(u32, i) }
    g, err2 := grow(&a, s, 100, 7)
    assert(err2 == ok && len(g) == 100 && g[3] == 3 && g[4] == 7 && g[99] == 7)
    unsafe { assert(raw.slice_block(g).addr == raw.slice_block(s).addr) }
    // no longer the last block: a copy
    other: []u8
    other, err3 := make(&a, 1)
    assert(err3 == ok && len(other) == 1)
    h, err4 := grow(&a, g, 200, 9)
    assert(err4 == ok && h[99] == 7 && h[100] == 9)
    unsafe { assert(raw.slice_block(h).addr != raw.slice_block(g).addr) }
    arena_release(&ar)
}
