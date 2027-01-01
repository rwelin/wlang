# std/map

Hash maps (spec §18.8). A `Map(K, V, ops)` maps keys of type K
to values of type V with open addressing and linear probing. How keys
are hashed and compared is a compile-time ops bundle `KeyOps(K)` (`INT`,
`U64` and `STRING` are provided), so lookups are direct calls and stay
pure, and any type can be a key. Each map has a seed, which its key
hash mixes in.

The provided hashes are fast, not flood-resistant: for keys an
attacker chooses, use a bundle whose hash is `hash.siphash` and a
random seed (`init_seeded`).

Errors: `OutOfMemory`.

```w
ages: map.Map(string, int, map.STRING) = map.init(sys.alloc)
defer map.release(&ages)
err := map.put(&ages, "ada", 36)
if err == ok { err = map.put(&ages, "alan", 41) }
assert(err == ok)
if age := map.get(&ages, "ada") {
    assert(age == 36)
}
assert(map.count(&ages) == 2 && !map.has(&ages, "grace"))
```

Declarations: [`KeyOps`](#keyops) · [`Map`](#map) · [`init`](#init) · [`init_seeded`](#init_seeded) · [`release`](#release) · [`count`](#count) · [`hash_int`](#hash_int) · [`hash_u64`](#hash_u64) · [`hash_string`](#hash_string) · [`INT`](#int) · [`U64`](#u64) · [`STRING`](#string) · [`put`](#put) · [`reserve`](#reserve) · [`get`](#get) · [`get_ptr`](#get_ptr) · [`has`](#has) · [`remove`](#remove) · [`clear`](#clear) · [`keys`](#keys) · [`Iter`](#iter) · [`iter`](#iter-1) · [`Entry`](#entry) · [`next`](#next)

## `KeyOps`

```w
pub KeyOps :: fn($K: type) -> type
```

Returns the type of the ops bundle of keys of type K: a hash of a key
under a seed, and the equality the hash agrees with (`eq(a, b)` implies
`hash(s, a) == hash(s, b)`).

Example:

```w
// A key type with its own hash and equality.
Point :: struct { x: int; y: int }
hash_point :: fn(seed: u64, p: Point) -> u64 { return map.hash_int(map.hash_int(seed, p.x), p.y) }
eq_point :: fn(a: Point, b: Point) -> bool { return a.x == b.x && a.y == b.y }
POINT :: map.KeyOps(Point).{ hash = hash_point, eq = eq_point }

m: map.Map(Point, string, POINT) = map.init(sys.alloc)
defer map.release(&m)
err := map.put(&m, Point.{ x = 1, y = 2 }, "here")
assert(err == ok && map.has(&m, Point.{ x = 1, y = 2 }))
```

## `Map`

```w
pub Map :: fn($K: type, $V: type, $ops: KeyOps(K)) -> type
```

Returns the type of a map from K to V with keys hashed and compared by
ops.

A map holds its allocator, so it has no zero value: make one with
`init` and free it with `release`.

## `init`

```w
pub init :: fn(a: *Allocator) -> Map($K, $V, $ops)
```

Returns an empty map with seed 0 that allocates from a; it allocates
nothing yet. K, V and ops come from the expected type (spec
generic.infer.expected): `m: Map(string, int, STRING) = init(a)`.

## `init_seeded`

```w
pub init_seeded :: fn(a: *Allocator, seed: u64) -> Map($K, $V, $ops)
```

Returns an empty map with the given seed that allocates from a; it
allocates nothing yet. K, V and ops come from the expected type, as for
`init`.

## `release`

```w
pub release :: fn(m: *Map($K, $V, $ops))
```

Frees m's storage and leaves m empty; m may be used again.

## `count`

```w
pub count :: fn(m: *Map($K, $V, $ops)) -> int
```

Returns the number of keys in m.

Pure.

## `hash_int`

```w
pub hash_int :: fn(seed: u64, k: int) -> u64
```

Returns a hash of k under seed (a 64-bit mix of k ^ seed).

Pure.

## `hash_u64`

```w
pub hash_u64 :: fn(seed: u64, k: u64) -> u64
```

Returns a hash of k under seed (a 64-bit mix of k ^ seed).

Pure.

## `hash_string`

```w
pub hash_string :: fn(seed: u64, s: string) -> u64
```

Returns the 64-bit FNV-1a hash of the bytes of s, started from FNV's
offset basis ^ seed (spec std.map.hashes).

Pure.

## `INT`

```w
pub INT :: KeyOps(int).{ hash = hash_int, eq = eq_int }
```

The ops of int keys: `hash_int` and `==`.

## `U64`

```w
pub U64 :: KeyOps(u64).{ hash = hash_u64, eq = eq_u64 }
```

The ops of u64 keys: `hash_u64` and `==`.

## `STRING`

```w
pub STRING :: KeyOps(string).{ hash = hash_string, eq = eq_string }
```

The ops of string keys: `hash_string` and `==`.

## `put`

```w
pub put :: fn(m: *Map($K, $V, $ops), k: K, v: V) -> Error
```

Sets the value of k in m to v, adding k if it is not there.

Errors: `OutOfMemory` (m is unchanged). Cost: amortised O(1).

## `reserve`

```w
pub reserve :: fn(m: *Map($K, $V, $ops), n: int) -> Error
    requires n >= 0
    requires is_zeroable(K) && is_zeroable(V)
```

Makes room for n more keys in m, so that adding them does not
allocate.

Errors: `OutOfMemory` (m is unchanged).

## `get`

```w
pub get :: fn(m: *Map($K, $V, $ops), k: K) -> ?V
```

Returns the value of k in m, or none.

Pure.

## `get_ptr`

```w
pub get_ptr :: fn(m: *Map($K, $V, $ops), k: K) -> ?*V
```

Returns a pointer to the value of k in m, for changing it in place, or
none.

The pointer is stale (traps) once m grows or is released.

Example:

```w
counts: map.Map(string, int, map.STRING) = map.init(sys.alloc)
defer map.release(&counts)
words := [4]string.{ "a", "b", "a", "a" }
for w in words {
    if n := map.get_ptr(&counts, w) {
        n.* += 1
    } else {
        err := map.put(&counts, w, 1)
        assert(err == ok)
    }
}
assert(unwrap(map.get(&counts, "a")) == 3)
```

## `has`

```w
pub has :: fn(m: *Map($K, $V, $ops), k: K) -> bool
```

Reports whether m has the key k.

Pure.

## `remove`

```w
pub remove :: fn(m: *Map($K, $V, $ops), k: K) -> bool
```

Removes k from m and reports whether it was there.

## `clear`

```w
pub clear :: fn(m: *Map($K, $V, $ops))
```

Removes every key of m and keeps its storage.

## `keys`

```w
pub keys :: fn(m: *Map($K, $V, $ops), a: *Allocator) -> ([]K, Error)
```

Returns the keys of m in a new slice from a, in the order of `next`
(spec std.map.order).

Free the slice with `mem.free_slice`. Errors: `OutOfMemory`.

## `Iter`

```w
pub Iter :: fn($K: type, $V: type, $ops: KeyOps(K)) -> type
```

Returns the type of an iterator over a Map(K, V, ops) (`iter`).

## `iter`

```w
pub iter :: fn(m: *Map($K, $V, $ops)) -> Iter(K, V, ops)
```

Returns an iterator over the keys and values of m, in an unspecified but
deterministic order (spec std.map.order); it allocates nothing.

m must not change while the iterator is used.

Example:

```w
m: map.Map(int, int, map.INT) = map.init(sys.alloc)
defer map.release(&m)
for i in 0..10 {
    err := map.put(&m, i, i * i)
    assert(err == ok)
}
sum := 0
it := map.iter(&m)
while e := map.next(&it) { sum += e.value }
assert(sum == 285)
```

## `Entry`

```w
pub Entry :: fn($K: type, $V: type) -> type
```

Returns the type of a key and its value (`next`).

## `next`

```w
pub next :: fn(it: *Iter($K, $V, $ops)) -> ?Entry(K, V)
```

Returns the next key of it and its value, or none after the last one.

