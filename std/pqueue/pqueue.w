// std/pqueue: priority queues. A `Queue(T, less)` is a binary heap in a
// `list.List(T)`: `push` adds a value and `pop` removes the least by
// `less` (a compile-time parameter, as in `std/sort`), both in O(log n).
// For the greatest first, pass the reversed order.
//
// Errors: `OutOfMemory`.
list :: import "std/list"

// Returns the type of a priority queue of T ordered by less.
//
// A queue holds its allocator, so it has no zero value: make one with
// `init` and free it with `release`.
pub Queue :: fn($T: type, $less: fn(a: T, b: T) -> bool) -> type {
    return struct {
        heap: list.List(T)      // heap[0] is the least; each parent is not greater than its children
    }
}

// Returns an empty queue that allocates from a; it allocates nothing yet.
// T and less come from the expected type (spec generic.infer.expected):
// `q: Queue(int, less) = init(a)`.
pub init :: fn(a: *Allocator) -> Queue($T, $less) {
    return Queue(T, less).{ heap = list.init(a) }
}

// Frees q's storage and leaves q empty; q may be used again.
pub release :: fn(q: *Queue($T, $less)) { list.release(&q.heap) }

// Returns the number of values in q.
//
// Pure.
pub count :: fn(q: *Queue($T, $less)) -> int { return list.count(&q.heap) }

// Adds v to q.
//
// Errors: `OutOfMemory` (q is unchanged). Cost: O(log n), amortised.
pub push :: fn(q: *Queue($T, $less), v: T) -> Error {
    err := list.push(&q.heap, v)
    if err != ok { return err }
    h := list.items(&q.heap)
    i := len(h) - 1
    while i > 0 {
        p := (i - 1) / 2
        if !less(v, h[p]) { break }
        h[i] = h[p]
        i = p
    }
    h[i] = v
    return ok
}

// Returns a least value of q, without removing it.
//
// Pure.
pub peek :: fn(q: *Queue($T, $less)) -> T
    requires count(q) > 0
{
    return list.get(&q.heap, 0)
}

// Removes a least value of q and returns it; of several least values, any
// one.
//
// Cost: O(log n).
pub pop :: fn(q: *Queue($T, $less)) -> T
    requires count(q) > 0
{
    h := list.items(&q.heap)
    top := h[0]
    last := list.pop(&q.heap)
    n := len(h) - 1
    if n == 0 { return top }
    i := 0
    while true {
        c := 2 * i + 1
        if c >= n { break }
        if c + 1 < n && less(h[c + 1], h[c]) { c += 1 }
        if !less(h[c], last) { break }
        h[i] = h[c]
        i = c
    }
    h[i] = last
    return top
}

// Removes every value of q and keeps its storage.
pub clear :: fn(q: *Queue($T, $less)) { list.clear(&q.heap) }
