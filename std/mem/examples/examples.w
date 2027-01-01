// The examples of std/mem, shown in its reference (std/STYLE.md §11).
mem :: import "std/mem"

test "example: mem" (sys: *System) {
    p, err := mem.new(sys.alloc, 42)
    assert(err == ok && p.* == 42)
    mem.free(sys.alloc, p)
    xs: []int
    xs, err2 := mem.make(sys.alloc, 4)
    assert(err2 == ok)
    defer mem.free_slice(sys.alloc, xs)
    assert(len(xs) == 4 && xs[3] == 0)
}

test "example: mem.arena" (sys: *System) {
    ar := mem.arena(sys.alloc, 4096)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    for round in 0..3 {
        xs, err := mem.make_fill(&a, 100, round)
        assert(err == ok && xs[99] == round)
        mem.arena_reset(&ar)        // frees xs: it is stale now
    }
}

test "example: mem.tracking" (sys: *System) {
    t := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&t)
    p, err := mem.new(&a, 1.5)
    assert(err == ok && mem.live_blocks(&t) == 1)
    mem.free(&a, p)
    assert(mem.live_blocks(&t) == 0 && mem.live_bytes(&t) == 0)
}
