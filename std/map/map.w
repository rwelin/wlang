// std/map: hash maps (spec §18.8). A `Map(K, V, ops)` maps keys of type K
// to values of type V with open addressing and linear probing. How keys
// are hashed and compared is a compile-time ops bundle `KeyOps(K)` (`INT`,
// `U64` and `STRING` are provided), so lookups are direct calls and stay
// pure, and any type can be a key. Each map has a seed, which its key
// hash mixes in.
//
// The provided hashes are fast, not flood-resistant: for keys an
// attacker chooses, use a bundle whose hash is `hash.siphash` and a
// random seed (`init_seeded`).
//
// Errors: `OutOfMemory`.
mem :: import "std/mem"

// Returns the type of the ops bundle of keys of type K: a hash of a key
// under a seed, and the equality the hash agrees with (`eq(a, b)` implies
// `hash(s, a) == hash(s, b)`).
pub KeyOps :: fn($K: type) -> type {
    return struct {
        pub hash: fn(seed: u64, k: K) -> u64    // the hash of k under seed
        pub eq:   fn(a: K, b: K) -> bool        // whether a and b are the same key
    }
}

// Returns the type of a map from K to V with keys hashed and compared by
// ops.
//
// A map holds its allocator, so it has no zero value: make one with
// `init` and free it with `release`.
pub Map :: fn($K: type, $V: type, $ops: KeyOps(K)) -> type {
    return struct {
        alloc: *Allocator
        seed:  u64
        keys:  []K
        vals:  []V
        used:  []bool
        count: int
    }
}

// Returns an empty map with seed 0 that allocates from a; it allocates
// nothing yet. K, V and ops come from the expected type (spec
// generic.infer.expected): `m: Map(string, int, STRING) = init(a)`.
pub init :: fn(a: *Allocator) -> Map($K, $V, $ops) {
    return Map(K, V, ops).{ alloc = a }
}

// Returns an empty map with the given seed that allocates from a; it
// allocates nothing yet. K, V and ops come from the expected type, as for
// `init`.
pub init_seeded :: fn(a: *Allocator, seed: u64) -> Map($K, $V, $ops) {
    return Map(K, V, ops).{ alloc = a, seed = seed }
}

// Frees m's storage and leaves m empty; m may be used again.
pub release :: fn(m: *Map($K, $V, $ops)) {
    mem.free_slice(m.alloc, m.keys)
    mem.free_slice(m.alloc, m.vals)
    mem.free_slice(m.alloc, m.used)
    m.keys = .{}
    m.vals = .{}
    m.used = .{}
    m.count = 0
}

// Returns the number of keys in m.
//
// Pure.
pub count :: fn(m: *Map($K, $V, $ops)) -> int { return m.count }

// Returns a hash of k under seed (a 64-bit mix of k ^ seed).
//
// Pure.
pub hash_int :: fn(seed: u64, k: int) -> u64 { return hash_u64(seed, bitcast(u64, k)) }

// Returns a hash of k under seed (a 64-bit mix of k ^ seed).
//
// Pure.
pub hash_u64 :: fn(seed: u64, k: u64) -> u64 {
    x := k ^ seed
    x = (x ^ (x >> 33)) *% 0xff51afd7ed558ccd
    x = (x ^ (x >> 33)) *% 0xc4ceb9fe1a85ec53
    return x ^ (x >> 33)
}

// Returns the 64-bit FNV-1a hash of the bytes of s, started from FNV's
// offset basis ^ seed (spec std.map.hashes).
//
// Pure.
pub hash_string :: fn(seed: u64, s: string) -> u64 {
    h: u64 = 0xcbf29ce484222325 ^ seed
    for i in 0..len(s) {
        h = (h ^ cast(u64, s[i])) *% 0x100000001b3
    }
    return h
}

eq_int :: fn(a: int, b: int) -> bool { return a == b }
eq_u64 :: fn(a: u64, b: u64) -> bool { return a == b }
eq_string :: fn(a: string, b: string) -> bool { return a == b }

// The ops of int keys: `hash_int` and `==`.
pub INT :: KeyOps(int).{ hash = hash_int, eq = eq_int }
// The ops of u64 keys: `hash_u64` and `==`.
pub U64 :: KeyOps(u64).{ hash = hash_u64, eq = eq_u64 }
// The ops of string keys: `hash_string` and `==`.
pub STRING :: KeyOps(string).{ hash = hash_string, eq = eq_string }

// The slot of k, or of the empty slot where it would go (len(keys) > 0,
// and there is always an empty slot).
find :: fn(m: *Map($K, $V, $ops), k: K) -> int {
    // constants, so that the calls are direct and get, has stay pure
    // (fn.pure.local)
    hash :: ops.hash
    eq :: ops.eq
    mask := len(m.keys) - 1
    i := cast(int, hash(m.seed, k) & cast(u64, mask))
    while m.used[i] && !eq(m.keys[i], k) { i = (i + 1) & mask }
    return i
}

rehash :: fn(m: *Map($K, $V, $ops), n: int, k: K, v: V) -> Error {
    keys, e1 := mem.make_fill(m.alloc, n, k)
    if e1 != ok { return e1 }
    vals, e2 := mem.make_fill(m.alloc, n, v)
    if e2 != ok {
        mem.free_slice(m.alloc, keys)
        return e2
    }
    used: []bool
    used, e3 := mem.make(m.alloc, n)
    if e3 != ok {
        mem.free_slice(m.alloc, keys)
        mem.free_slice(m.alloc, vals)
        return e3
    }
    nm := Map(K, V, ops).{ alloc = m.alloc, seed = m.seed, keys = keys, vals = vals, used = used, count = m.count }
    for i in 0..len(m.keys) {
        if m.used[i] {
            j := find(&nm, m.keys[i])
            nm.keys[j] = m.keys[i]
            nm.vals[j] = m.vals[i]
            nm.used[j] = true
        }
    }
    release(m)
    m.* = nm
    return ok
}

// Sets the value of k in m to v, adding k if it is not there.
//
// Errors: `OutOfMemory` (m is unchanged). Cost: amortised O(1).
pub put :: fn(m: *Map($K, $V, $ops), k: K, v: V) -> Error {
    if (m.count + 1) * 4 > len(m.keys) * 3 {
        err := rehash(m, max(2 * len(m.keys), 8), k, v)
        if err != ok { return err }
    }
    i := find(m, k)
    if !m.used[i] {
        m.used[i] = true
        m.keys[i] = k
        m.count += 1
    }
    m.vals[i] = v
    return ok
}

// Makes room for n more keys in m, so that adding them does not
// allocate.
//
// Errors: `OutOfMemory` (m is unchanged).
pub reserve :: fn(m: *Map($K, $V, $ops), n: int) -> Error
    requires n >= 0
    requires is_zeroable(K) && is_zeroable(V)
{
    want := len(m.keys)
    if want == 0 { want = 8 }
    while (m.count + n) * 4 > want * 3 { want *= 2 }
    if want == len(m.keys) { return ok }
    k: K
    v: V
    return rehash(m, want, k, v)
}

// Returns the value of k in m, or none.
//
// Pure.
pub get :: fn(m: *Map($K, $V, $ops), k: K) -> ?V {
    if m.count == 0 { return none }
    i := find(m, k)
    if !m.used[i] { return none }
    return m.vals[i]
}

// Returns a pointer to the value of k in m, for changing it in place, or
// none.
//
// The pointer is stale (traps) once m grows or is released.
pub get_ptr :: fn(m: *Map($K, $V, $ops), k: K) -> ?*V {
    if m.count == 0 { return none }
    i := find(m, k)
    if !m.used[i] { return none }
    return &m.vals[i]
}

// Reports whether m has the key k.
//
// Pure.
pub has :: fn(m: *Map($K, $V, $ops), k: K) -> bool {
    if m.count == 0 { return false }
    return m.used[find(m, k)]
}

// Removes k from m and reports whether it was there.
pub remove :: fn(m: *Map($K, $V, $ops), k: K) -> bool {
    hash :: ops.hash
    if m.count == 0 { return false }
    mask := len(m.keys) - 1
    i := find(m, k)
    if !m.used[i] { return false }
    m.used[i] = false
    m.count -= 1
    j := (i + 1) & mask
    while m.used[j] {
        home := cast(int, hash(m.seed, m.keys[j]) & cast(u64, mask))
        // move j back to i if its home is not cyclically in (i, j]
        if (j > i && (home <= i || home > j)) || (j < i && home <= i && home > j) {
            m.keys[i] = m.keys[j]
            m.vals[i] = m.vals[j]
            m.used[i] = true
            m.used[j] = false
            i = j
        }
        j = (j + 1) & mask
    }
    return true
}

// Removes every key of m and keeps its storage.
pub clear :: fn(m: *Map($K, $V, $ops)) {
    for i in 0..len(m.used) { m.used[i] = false }
    m.count = 0
}

// Returns the keys of m in a new slice from a, in the order of `next`
// (spec std.map.order).
//
// Free the slice with `mem.free_slice`. Errors: `OutOfMemory`.
pub keys :: fn(m: *Map($K, $V, $ops), a: *Allocator) -> ([]K, Error) {
    if m.count == 0 { return []K.{}, ok }
    r, err := mem.make_fill(a, m.count, m.keys[0])
    if err != ok { return _, err }
    n := 0
    for i in 0..len(m.keys) {
        if m.used[i] {
            r[n] = m.keys[i]
            n += 1
        }
    }
    return r, ok
}

// Returns the type of an iterator over a Map(K, V, ops) (`iter`).
pub Iter :: fn($K: type, $V: type, $ops: KeyOps(K)) -> type {
    return struct {
        m: *Map(K, V, ops)
        i: int
    }
}

// Returns an iterator over the keys and values of m, in an unspecified but
// deterministic order (spec std.map.order); it allocates nothing.
//
// m must not change while the iterator is used.
pub iter :: fn(m: *Map($K, $V, $ops)) -> Iter(K, V, ops) {
    return Iter(K, V, ops).{ m = m }
}

// Returns the type of a key and its value (`next`).
pub Entry :: fn($K: type, $V: type) -> type {
    return struct {
        pub key:   K
        pub value: V    // the value of key
    }
}

// Returns the next key of it and its value, or none after the last one.
pub next :: fn(it: *Iter($K, $V, $ops)) -> ?Entry(K, V) {
    m := it.m
    while it.i < len(m.used) {
        i := it.i
        it.i += 1
        if m.used[i] { return Entry(K, V).{ key = m.keys[i], value = m.vals[i] } }
    }
    return none
}
