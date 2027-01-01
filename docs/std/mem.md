# std/mem

Allocation (spec §18.4). Typed allocation through any
`Allocator` (`new`, `make`, `grow`, `free`), and two allocators built
on another one: an `Arena`, which frees everything at once, and a
leak-counting `Tracking` wrapper.

Errors: `OutOfMemory`.

```w
p, err := mem.new(sys.alloc, 42)
assert(err == ok && p.* == 42)
mem.free(sys.alloc, p)
xs: []int
xs, err2 := mem.make(sys.alloc, 4)
assert(err2 == ok)
defer mem.free_slice(sys.alloc, xs)
assert(len(xs) == 4 && xs[3] == 0)
```

Declarations: [`OutOfMemory`](#outofmemory) · [`new`](#new) · [`make`](#make) · [`make_fill`](#make_fill) · [`grow`](#grow) · [`free`](#free) · [`free_slice`](#free_slice) · [`copy`](#copy) · [`Arena`](#arena) · [`arena`](#arena-1) · [`arena_allocator`](#arena_allocator) · [`arena_reset`](#arena_reset) · [`arena_release`](#arena_release) · [`Tracking`](#tracking) · [`tracking`](#tracking-1) · [`tracking_allocator`](#tracking_allocator) · [`live_blocks`](#live_blocks) · [`live_bytes`](#live_bytes)

## `OutOfMemory`

```w
pub OutOfMemory :: core.OutOfMemory
```

An allocation failed.

## `new`

```w
pub new :: fn(a: *Allocator, v: $T) -> (*T, Error)
```

Returns a pointer to a new T from a, set to v.

Free it with `free`. Errors: `OutOfMemory`.

## `make`

```w
pub make :: fn(a: *Allocator, n: int) -> ([]$T, Error)
    requires n >= 0
    requires is_zeroable(T)
```

Returns a new slice of n zero values of T from a. T comes from the
expected type of the slice's position (spec
generic.infer.expected_results): `xs: []int` then `xs, err := make(a, n)`.

Free it with `free_slice`. Errors: `OutOfMemory`.

## `make_fill`

```w
pub make_fill :: fn(a: *Allocator, n: int, v: $T) -> ([]T, Error)
    requires n >= 0
```

Returns a new slice of n copies of v from a.

Free it with `free_slice`. Errors: `OutOfMemory`.

## `grow`

```w
pub grow :: fn(a: *Allocator, s: []$T, n: int, fill: T) -> ([]T, Error)
    requires n >= len(s)
```

Returns s grown to length n, the new elements set to fill.

It grows s in place if a can resize its block (core.alloc.resize);
otherwise it copies s into a new allocation and frees s. s must be from
a and start its allocation, or be empty. Errors: `OutOfMemory` (s is
then unchanged).

## `free`

```w
pub free :: fn(a: *Allocator, p: *$T)
```

Frees the value p points to, which was allocated from a (by `new`).

## `free_slice`

```w
pub free_slice :: fn(a: *Allocator, s: []$T)
```

Frees s, a slice allocated from a that starts its allocation (by
`make`, `make_fill` or `grow`); an empty s is a no-op.

## `copy`

```w
pub copy :: fn(dst: []$T, src: []T)
    requires len(dst) >= len(src)
```

Copies src into the start of dst.

## `Arena`

```w
pub Arena :: struct { … }
```

An allocator that hands out blocks from large chunks and frees them all
at once (spec mem.alloc.arena).

Freeing a single block does nothing; `arena_reset` frees every block
and keeps the chunks, `arena_release` returns the chunks to the parent.
An Arena must not be moved or copied while an `arena_allocator` of it
is in use.

## `arena`

```w
pub arena :: fn(parent: *Allocator, chunk_size: int) -> Arena
    requires chunk_size > 0
```

Returns an empty Arena that takes chunks of at least chunk_size bytes
from parent; it allocates nothing yet.

Example:

```w
ar := mem.arena(sys.alloc, 4096)
defer mem.arena_release(&ar)
a := mem.arena_allocator(&ar)
for round in 0..3 {
    xs, err := mem.make_fill(&a, 100, round)
    assert(err == ok && xs[99] == round)
    mem.arena_reset(&ar)        // frees xs: it is stale now
}
```

## `arena_allocator`

```w
pub arena_allocator :: fn(ar: *Arena) -> Allocator
```

Returns the allocator of ar.

## `arena_reset`

```w
pub arena_reset :: fn(ar: *Arena)
```

Frees every block of ar at once: every pointer into the arena becomes
stale, and the chunks are reused.

## `arena_release`

```w
pub arena_release :: fn(ar: *Arena)
```

Returns all chunks of ar to its parent; ar is then empty and may be
used again.

## `Tracking`

```w
pub Tracking :: struct { … }
```

A leak-counting allocator: it allocates from its parent and counts the
blocks and bytes allocated through it and not yet freed (spec §18.4,
§19).

## `tracking`

```w
pub tracking :: fn(parent: *Allocator) -> Tracking
```

Returns a Tracking allocator over parent, with nothing counted.

Example:

```w
t := mem.tracking(sys.alloc)
a := mem.tracking_allocator(&t)
p, err := mem.new(&a, 1.5)
assert(err == ok && mem.live_blocks(&t) == 1)
mem.free(&a, p)
assert(mem.live_blocks(&t) == 0 && mem.live_bytes(&t) == 0)
```

## `tracking_allocator`

```w
pub tracking_allocator :: fn(t: *Tracking) -> Allocator
```

Returns the allocator of t.

## `live_blocks`

```w
pub live_blocks :: fn(t: *Tracking) -> int
```

Returns the number of blocks allocated through t and not yet freed.

## `live_bytes`

```w
pub live_bytes :: fn(t: *Tracking) -> int
```

Returns the number of bytes in the blocks allocated through t and not
yet freed.

