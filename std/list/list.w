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
// yet. T comes from the expected type (spec generic.infer.expected):
// `l: List(int) = init(a)`.
pub init :: fn(a: *Allocator) -> List($T) {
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
        b := mem.grow(l.alloc, l.buf, n, v) else return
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

// Returns the last element of l.
//
// Pure.
pub last :: fn(l: *List($T)) -> T
    requires l.count > 0
{
    return l.buf[l.count - 1]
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
    push(l, v) else return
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

// Makes room for n more elements in l, so that the next n pushes do not
// allocate.
//
// Errors: `OutOfMemory` (l is unchanged).
pub reserve :: fn(l: *List($T), n: int) -> Error
    requires n >= 0
    requires is_zeroable(T)
{
    if l.count + n <= len(l.buf) { return ok }
    zero: T
    b := mem.grow(l.alloc, l.buf, max(l.count + n, 2 * len(l.buf)), zero) else return
    l.buf = b
    return ok
}

// Appends the elements of xs to l, in order.
//
// Errors: `OutOfMemory` (l is unchanged). Cost: amortised O(len(xs)).
pub push_slice :: fn(l: *List($T), xs: []T) -> Error {
    if len(xs) == 0 { return ok }
    if l.count + len(xs) > len(l.buf) {
        b := mem.grow(l.alloc, l.buf, max(l.count + len(xs), 2 * len(l.buf)), xs[0]) else return
        l.buf = b
    }
    for x, i in xs { l.buf[l.count + i] = x }
    l.count += len(xs)
    return ok
}

// Removes the elements from index n on and keeps the storage.
pub shrink :: fn(l: *List($T), n: int)
    requires n >= 0 && n <= l.count
{
    l.count = n
}

// Removes element i of l and returns it, moving the last element into its
// place.
//
// Cost: O(1).
pub swap_remove :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
{
    v := l.buf[i]
    l.count -= 1
    l.buf[i] = l.buf[l.count]
    return v
}

// Returns the elements of l as a slice that owns their storage, and leaves
// l empty.
//
// Free the slice with `mem.free_slice` and l's allocator.
pub take :: fn(l: *List($T)) -> []T {
    if l.count == 0 {
        release(l)
        return []T.{}
    }
    s := l.buf[..l.count]
    l.buf = .{}
    l.count = 0
    return s
}
