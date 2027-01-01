// The examples of std/pool, shown in its reference (std/STYLE.md §11).
pool :: import "std/pool"

// A singly linked list whose links are handles.
Node :: struct {
    value: int
    next:  ?pool.Handle(Node)
}

test "example: pool" (sys: *System) {
    p: pool.Pool(Node) = pool.init(sys.alloc)
    defer pool.release(&p)
    head: ?pool.Handle(Node) = none
    for i in 0..3 {
        h, err := pool.add(&p, Node.{ value = i, next = head })
        assert(err == ok)
        head = h
    }
    sum := 0
    while head != none {
        n := pool.get(&p, unwrap(head))
        sum += n.value
        head = n.next
    }
    assert(sum == 3 && pool.count(&p) == 3)
}

test "example: pool.remove" (sys: *System) {
    p: pool.Pool(string) = pool.init(sys.alloc)
    defer pool.release(&p)
    h, err := pool.add(&p, "first")
    assert(err == ok && pool.get(&p, h).* == "first")
    pool.remove(&p, h)
    assert(!pool.valid(&p, h) && pool.try_get(&p, h) == none)
}
