# std/pool

Values addressed by generational handles (spec §18.6), the
recommended way to build linked structures. `add` stores a value in a
slot and returns a `Handle`; `remove` makes every handle to the slot
invalid, and a later `add` may reuse the slot under a new handle.
Handles are 8-byte plain data and stay valid when the pool grows.

Errors: `OutOfMemory`.

```w
// A singly linked list whose links are handles.
Node :: struct {
    value: int
    next:  ?pool.Handle(Node)
}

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
```

Declarations: [`Handle`](#handle) · [`Pool`](#pool) · [`init`](#init) · [`release`](#release) · [`add`](#add) · [`valid`](#valid) · [`get`](#get) · [`try_get`](#try_get) · [`remove`](#remove) · [`count`](#count) · [`bits`](#bits)

## `Handle`

```w
pub Handle :: fn($T: type) -> type
```

Returns the type of a handle to a T in a pool (spec std.pool.handle).

Its zero value is never valid.

## `Pool`

```w
pub Pool :: fn($T: type) -> type
```

Returns the type of a pool of T.

A pool holds its allocator, so it has no zero value: make one with
`init` and free it with `release`.

## `init`

```w
pub init :: fn(a: *Allocator) -> Pool($T)
```

Returns an empty pool that allocates from a; it allocates nothing yet.
T comes from the expected type (spec generic.infer.expected):
`p: Pool(Node) = init(a)`.

## `release`

```w
pub release :: fn(p: *Pool($T))
```

Frees p's storage and leaves it empty; every handle becomes invalid.

## `add`

```w
pub add :: fn(p: *Pool($T), v: T) -> (Handle(T), Error)
```

Stores v in p and returns a new handle to it.

Errors: `OutOfMemory` (p is unchanged).

## `valid`

```w
pub valid :: fn(p: *Pool($T), h: Handle(T)) -> bool
```

Reports whether h is valid in p: returned by `add` and not removed
since (spec std.pool.valid).

Pure.

## `get`

```w
pub get :: fn(p: *Pool($T), h: Handle(T)) -> *T
    requires valid(p, h)
```

Returns a pointer to the value of h.

The pointer is stale once the pool grows or is released, so keep
handles, not pointers.

## `try_get`

```w
pub try_get :: fn(p: *Pool($T), h: Handle(T)) -> ?*T
```

Returns a pointer to the value of h, or none if h is not valid.

The pointer is stale once the pool grows or is released.

## `remove`

```w
pub remove :: fn(p: *Pool($T), h: Handle(T))
    requires valid(p, h)
```

Removes the value of h; every handle to it becomes invalid.

Example:

```w
p: pool.Pool(string) = pool.init(sys.alloc)
defer pool.release(&p)
h, err := pool.add(&p, "first")
assert(err == ok && pool.get(&p, h).* == "first")
pool.remove(&p, h)
assert(!pool.valid(&p, h) && pool.try_get(&p, h) == none)
```

## `count`

```w
pub count :: fn(p: *Pool($T)) -> int
```

Returns the number of valid handles of p.

Pure.

## `bits`

```w
pub bits :: fn(h: Handle($T)) -> u64
```

Returns h as a u64, for hashing, comparing and serialising handles.

Pure.

