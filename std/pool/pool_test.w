// The tests of std/pool.

Node :: struct { value: int; next: Handle(Node) }

test "add, get, remove, stale handles" (sys: *System) {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)
    p: Pool(string) = init(&a)
    h1, e1 := add(&p, "one")
    h2, e2 := add(&p, "two")
    assert(e1 == ok && e2 == ok && count(&p) == 2)
    assert(get(&p, h1).* == "one" && get(&p, h2).* == "two")
    remove(&p, h1)
    assert(!valid(&p, h1) && try_get(&p, h1) == none && count(&p) == 1)
    h3, e3 := add(&p, "three")        // reuses slot 0 with a new generation
    assert(e3 == ok && h3.index == h1.index && bits(h3) != bits(h1))
    assert(!valid(&p, h1) && get(&p, h3).* == "three")
    zero: Handle(string)
    assert(!valid(&p, zero))
    for i in 0..100 {
        _, e := add(&p, "more")
        assert(e == ok)
    }
    assert(count(&p) == 102 && get(&p, h2).* == "two")
    release(&p)
    assert(mem.live_blocks(&tr) == 0)
}

test "a linked list through handles" (sys: *System) {
    p: Pool(Node) = init(sys.alloc)
    defer release(&p)
    head: Handle(Node)
    for i in 0..10 {
        h, err := add(&p, Node.{ value = i, next = head })
        assert(err == ok)
        head = h
    }
    total := 0
    while true {
        n := try_get(&p, head)
        if n == none { break }
        total += unwrap(n).value
        head = unwrap(n).next
    }
    assert(total == 45)
}
