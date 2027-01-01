# std/pqueue

Priority queues. A `Queue(T, less)` is a binary heap in a
`list.List(T)`: `push` adds a value and `pop` removes the least by
`less` (a compile-time parameter, as in `std/sort`), both in O(log n).
For the greatest first, pass the reversed order.

Errors: `OutOfMemory`.

```w
// The order of a min-queue of ints.
less :: fn(a: int, b: int) -> bool { return a < b }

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
```

Declarations: [`Queue`](#queue) · [`init`](#init) · [`release`](#release) · [`count`](#count) · [`push`](#push) · [`peek`](#peek) · [`pop`](#pop) · [`clear`](#clear)

## `Queue`

```w
pub Queue :: fn($T: type, $less: fn(a: T, b: T) -> bool) -> type
```

Returns the type of a priority queue of T ordered by less.

A queue holds its allocator, so it has no zero value: make one with
`init` and free it with `release`.

## `init`

```w
pub init :: fn(a: *Allocator) -> Queue($T, $less)
```

Returns an empty queue that allocates from a; it allocates nothing yet.
T and less come from the expected type (spec generic.infer.expected):
`q: Queue(int, less) = init(a)`.

## `release`

```w
pub release :: fn(q: *Queue($T, $less))
```

Frees q's storage and leaves q empty; q may be used again.

## `count`

```w
pub count :: fn(q: *Queue($T, $less)) -> int
```

Returns the number of values in q.

Pure.

## `push`

```w
pub push :: fn(q: *Queue($T, $less), v: T) -> Error
```

Adds v to q.

Errors: `OutOfMemory` (q is unchanged). Cost: O(log n), amortised.

## `peek`

```w
pub peek :: fn(q: *Queue($T, $less)) -> T
    requires count(q) > 0
```

Returns a least value of q, without removing it.

Pure.

## `pop`

```w
pub pop :: fn(q: *Queue($T, $less)) -> T
    requires count(q) > 0
```

Removes a least value of q and returns it; of several least values, any
one.

Cost: O(log n).

## `clear`

```w
pub clear :: fn(q: *Queue($T, $less))
```

Removes every value of q and keeps its storage.

