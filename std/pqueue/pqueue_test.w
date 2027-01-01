// The tests of std/pqueue.
testing :: import "std/testing"

less_int :: fn(a: int, b: int) -> bool { return a < b }

test "values come out in order" (sys: *System) {
    q: Queue(int, less_int) = init(sys.alloc)
    defer release(&q)
    s: u64 = 7
    for i in 0..300 {
        s ^= s << 13
        s ^= s >> 7
        s ^= s << 17
        err := push(&q, cast(int, s % 100))
        assert(err == ok)
        if i % 3 == 2 { _ = pop(&q) }
    }
    assert(count(&q) == 200)
    prev := -1
    while count(&q) > 0 {
        least := peek(&q)
        x := pop(&q)
        assert(x == least && x >= prev)
        prev = x
    }
    clear(&q)
}

test "push leaves the queue unchanged when it runs out of memory" (sys: *System) {
    f := testing.failing(sys.alloc, 1)
    a := testing.failing_allocator(&f)
    q: Queue(int, less_int) = init(&a)
    for i in 0..4 {
        err := push(&q, 10 - i)
        assert(err == ok)
    }
    err := push(&q, 0)
    assert(err == testing.OutOfMemory && count(&q) == 4 && peek(&q) == 7)
    release(&q)
}
