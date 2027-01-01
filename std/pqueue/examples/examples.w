// The examples of std/pqueue, shown in its reference (std/STYLE.md §11).
pqueue :: import "std/pqueue"

// The order of a min-queue of ints.
less :: fn(a: int, b: int) -> bool { return a < b }

test "example: pqueue" (sys: *System) {
    q: pqueue.Queue(int, less) = pqueue.init(sys.alloc)
    defer pqueue.release(&q)
    xs := [5]int.{ 5, 1, 4, 2, 3 }
    for x in xs {
        err := pqueue.push(&q, x)
        assert(err == ok)
    }
    first := pqueue.pop(&q)
    second := pqueue.pop(&q)
    assert(first == 1 && second == 2 && pqueue.count(&q) == 3)
}
