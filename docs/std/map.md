# std/map

Hash maps (spec §18.8). A `Map(K, V, hash)` maps keys of type
K to values of type V with open addressing and linear probing. Keys are
compared with `==`; the hash function is a compile-time parameter of
the type (`hash_int` and `hash_string` are provided), so lookups are
direct calls and stay pure.

Errors: `OutOfMemory`.

```w
ages := map.init(string, int, map.hash_string, sys.alloc)
defer map.release(&ages)
err := map.put(&ages, "ada", 36)
if err == ok { err = map.put(&ages, "alan", 41) }
assert(err == ok)
if age := map.get(&ages, "ada") {
    assert(age == 36)
}
assert(map.count(&ages) == 2 && !map.has(&ages, "grace"))
```

Declarations: [`Map`](#map) · [`init`](#init) · [`release`](#release) · [`count`](#count) · [`hash_int`](#hash_int) · [`hash_string`](#hash_string) · [`put`](#put) · [`get`](#get) · [`has`](#has) · [`remove`](#remove) · [`keys`](#keys)

## `Map`

```w
pub Map :: fn($K: type, $V: type, $hash: fn(k: K) -> u64) -> type
```

Returns the type of a map from K to V that hashes keys with hash.

A map holds its allocator, so it has no zero value: make one with
`init` and free it with `release`.

## `init`

```w
pub init :: fn($K: type, $V: type, $hash: fn(k: K) -> u64, a: *Allocator) -> Map(K, V, hash)
```

Returns an empty map that allocates from a; it allocates nothing yet.

## `release`

```w
pub release :: fn(m: *Map($K, $V, $hash))
```

Frees m's storage and leaves m empty; m may be used again.

## `count`

```w
pub count :: fn(m: *Map($K, $V, $hash)) -> int
```

Returns the number of keys in m.

Pure.

## `hash_int`

```w
pub hash_int :: fn(k: int) -> u64
```

Returns a hash of k (a 64-bit mix function).

Pure.

## `hash_string`

```w
pub hash_string :: fn(s: string) -> u64
```

Returns the 64-bit FNV-1a hash of the bytes of s (spec std.map.hashes).

Pure.

## `put`

```w
pub put :: fn(m: *Map($K, $V, $hash), k: K, v: V) -> Error
```

Sets the value of k in m to v, adding k if it is not there.

Errors: `OutOfMemory` (m is unchanged). Cost: amortised O(1).

## `get`

```w
pub get :: fn(m: *Map($K, $V, $hash), k: K) -> ?V
```

Returns the value of k in m, or none.

Pure.

## `has`

```w
pub has :: fn(m: *Map($K, $V, $hash), k: K) -> bool
```

Reports whether m has the key k.

Pure.

## `remove`

```w
pub remove :: fn(m: *Map($K, $V, $hash), k: K) -> bool
```

Removes k from m and reports whether it was there.

## `keys`

```w
pub keys :: fn(m: *Map($K, $V, $hash), a: *Allocator) -> ([]K, Error)
```

Returns the keys of m in a new slice from a, in an unspecified but
deterministic order (spec std.map.order).

Free the slice with `mem.free_slice`. Errors: `OutOfMemory`.

