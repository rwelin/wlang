// std/list: growable arrays (spec §18.7). A `List(T)` keeps its elements
// in one allocation that doubles when it is full; `items` views them as a
// slice for `for` loops. T may be any type, zeroable or not.
//
// Errors: `OutOfMemory`.
mem :: import "std/mem"

// Returns the type of a list of T.
//
// A list holds its allocator, so it has no zero value: make one with
// `init` and free it with `release`.
pub List :: fn($T: type) -> type {
    return struct {
        alloc: *Allocator
        buf:   []T      // the allocation; buf[..count] are the elements
        count: int
    }
}

// Returns an empty list of T that allocates from a; it allocates nothing
// yet.
pub init :: fn($T: type, a: *Allocator) -> List(T) {
    return List(T).{ alloc = a }
}

// Frees l's storage and leaves l empty; l may be used again.
pub release :: fn(l: *List($T)) {
    mem.free_slice(l.alloc, l.buf)
    l.buf = .{}
    l.count = 0
}

// Returns the number of elements of l.
//
// Pure.
pub count :: fn(l: *List($T)) -> int { return l.count }

// Returns the elements of l, in order, as a view of its storage.
//
// The view is stale once the list grows or is released.
pub items :: fn(l: *List($T)) -> []T { return l.buf[..l.count] }

// Appends v to l.
//
// Errors: `OutOfMemory` (l is unchanged). Cost: amortised O(1).
pub push :: fn(l: *List($T), v: T) -> Error
    ensures l.count >= 0
{
    if l.count == len(l.buf) {
        n := 2 * len(l.buf)
        if n < 4 { n = 4 }
        b, err := mem.grow(l.alloc, l.buf, n, v)
        if err != ok { return err }
        l.buf = b
    }
    l.buf[l.count] = v
    l.count += 1
    return ok
}

// Removes the last element of l and returns it.
pub pop :: fn(l: *List($T)) -> T
    requires l.count > 0
{
    l.count -= 1
    return l.buf[l.count]
}

// Returns element i of l.
//
// Pure.
pub get :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
{
    return l.buf[i]
}

// Sets element i of l to v.
pub set :: fn(l: *List($T), i: int, v: T)
    requires i >= 0 && i < l.count
{
    l.buf[i] = v
}

// Inserts v at index i of l, moving elements i.. up by one.
//
// Errors: `OutOfMemory` (l is unchanged). Cost: O(count(l) - i).
pub insert :: fn(l: *List($T), i: int, v: T) -> Error
    requires i >= 0 && i <= l.count
{
    err := push(l, v)
    if err != ok { return err }
    k := l.count - 1
    while k > i {
        l.buf[k] = l.buf[k - 1]
        k -= 1
    }
    l.buf[i] = v
    return ok
}

// Removes element i of l and returns it, moving elements i+1.. down by
// one.
//
// Cost: O(count(l) - i).
pub remove_at :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
{
    v := l.buf[i]
    for k in i..l.count - 1 { l.buf[k] = l.buf[k + 1] }
    l.count -= 1
    return v
}

// Removes every element of l and keeps its storage.
pub clear :: fn(l: *List($T)) { l.count = 0 }
