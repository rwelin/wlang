# std/list

Growable arrays (spec §18.7). A `List(T)` keeps its elements
in one allocation that doubles when it is full; `items` views them as a
slice for `for` loops. T may be any type, zeroable or not.

Errors: `OutOfMemory`.

```w
l: list.List(int) = list.init(sys.alloc)
defer list.release(&l)
for i in 0..10 {
    err := list.push(&l, i * i)
    assert(err == ok)
}
sum := 0
for x in list.items(&l) { sum += x }
assert(list.last(&l) == 81)      // reads the last element
top := list.pop(&l)              // removes it
assert(sum == 285 && top == 81 && list.count(&l) == 9)
```

Declarations: [`List`](#list) · [`init`](#init) · [`release`](#release) · [`count`](#count) · [`items`](#items) · [`push`](#push) · [`pop`](#pop) · [`last`](#last) · [`get`](#get) · [`set`](#set) · [`insert`](#insert) · [`remove_at`](#remove_at) · [`clear`](#clear) · [`reserve`](#reserve) · [`push_slice`](#push_slice) · [`shrink`](#shrink) · [`swap_remove`](#swap_remove) · [`take`](#take)

## `List`

```w
pub List :: fn($T: type) -> type
```

Returns the type of a list of T.

A list holds its allocator, so it has no zero value: make one with
`init` and free it with `release`.

## `init`

```w
pub init :: fn(a: *Allocator) -> List($T)
```

Returns an empty list of T that allocates from a; it allocates nothing
yet. T comes from the expected type (spec generic.infer.expected):
`l: List(int) = init(a)`.

## `release`

```w
pub release :: fn(l: *List($T))
```

Frees l's storage and leaves l empty; l may be used again.

## `count`

```w
pub count :: fn(l: *List($T)) -> int
```

Returns the number of elements of l.

Pure.

## `items`

```w
pub items :: fn(l: *List($T)) -> []T
```

Returns the elements of l, in order, as a view of its storage.

The view is stale once the list grows or is released.

## `push`

```w
pub push :: fn(l: *List($T), v: T) -> Error
    ensures l.count >= 0
```

Appends v to l.

Errors: `OutOfMemory` (l is unchanged). Cost: amortised O(1).

## `pop`

```w
pub pop :: fn(l: *List($T)) -> T
    requires l.count > 0
```

Removes the last element of l and returns it.

## `last`

```w
pub last :: fn(l: *List($T)) -> T
    requires l.count > 0
```

Returns the last element of l.

Pure.

## `get`

```w
pub get :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
```

Returns element i of l.

Pure.

## `set`

```w
pub set :: fn(l: *List($T), i: int, v: T)
    requires i >= 0 && i < l.count
```

Sets element i of l to v.

## `insert`

```w
pub insert :: fn(l: *List($T), i: int, v: T) -> Error
    requires i >= 0 && i <= l.count
```

Inserts v at index i of l, moving elements i.. up by one.

Errors: `OutOfMemory` (l is unchanged). Cost: O(count(l) - i).

## `remove_at`

```w
pub remove_at :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
```

Removes element i of l and returns it, moving elements i+1.. down by
one.

Cost: O(count(l) - i).

## `clear`

```w
pub clear :: fn(l: *List($T))
```

Removes every element of l and keeps its storage.

## `reserve`

```w
pub reserve :: fn(l: *List($T), n: int) -> Error
    requires n >= 0
    requires is_zeroable(T)
```

Makes room for n more elements in l, so that the next n pushes do not
allocate.

Errors: `OutOfMemory` (l is unchanged).

## `push_slice`

```w
pub push_slice :: fn(l: *List($T), xs: []T) -> Error
```

Appends the elements of xs to l, in order.

Errors: `OutOfMemory` (l is unchanged). Cost: amortised O(len(xs)).

## `shrink`

```w
pub shrink :: fn(l: *List($T), n: int)
    requires n >= 0 && n <= l.count
```

Removes the elements from index n on and keeps the storage.

## `swap_remove`

```w
pub swap_remove :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
```

Removes element i of l and returns it, moving the last element into its
place.

Cost: O(1).

## `take`

```w
pub take :: fn(l: *List($T)) -> []T
```

Returns the elements of l as a slice that owns their storage, and leaves
l empty.

Free the slice with `mem.free_slice` and l's allocator.

Example:

```w
l: list.List(int) = list.init(sys.alloc)
xs := [3]int.{ 1, 2, 3 }
err := list.push_slice(&l, xs[..])
assert(err == ok)
s := list.take(&l)          // s owns the storage now; l is empty
defer mem.free_slice(sys.alloc, s)
assert(len(s) == 3 && list.count(&l) == 0)
```

