// std/map: hash maps (spec §18.8). A `Map(K, V, hash)` maps keys of type
// K to values of type V with open addressing and linear probing. Keys are
// compared with `==`; the hash function is a compile-time parameter of
// the type (`hash_int` and `hash_string` are provided), so lookups are
// direct calls and stay pure.
//
// Errors: `OutOfMemory`.
mem :: import "std/mem"

// Returns the type of a map from K to V that hashes keys with hash.
//
// A map holds its allocator, so it has no zero value: make one with
// `init` and free it with `release`.
pub Map :: fn($K: type, $V: type, $hash: fn(k: K) -> u64) -> type {
    return struct {
        alloc: *Allocator
        keys:  []K
        vals:  []V
        used:  []bool
        count: int
    }
}

// Returns an empty map that allocates from a; it allocates nothing yet.
pub init :: fn($K: type, $V: type, $hash: fn(k: K) -> u64, a: *Allocator) -> Map(K, V, hash) {
    return Map(K, V, hash).{ alloc = a }
}

// Frees m's storage and leaves m empty; m may be used again.
pub release :: fn(m: *Map($K, $V, $hash)) {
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
pub count :: fn(m: *Map($K, $V, $hash)) -> int { return m.count }

// Returns a hash of k (a 64-bit mix function).
//
// Pure.
pub hash_int :: fn(k: int) -> u64 {
    x := bitcast(u64, k)
    x = (x ^ (x >> 33)) *% 0xff51afd7ed558ccd
    x = (x ^ (x >> 33)) *% 0xc4ceb9fe1a85ec53
    return x ^ (x >> 33)
}

// Returns the 64-bit FNV-1a hash of the bytes of s (spec std.map.hashes).
//
// Pure.
pub hash_string :: fn(s: string) -> u64 {
    h: u64 = 0xcbf29ce484222325
    for i in 0..len(s) {
        h = (h ^ cast(u64, s[i])) *% 0x100000001b3
    }
    return h
}

// The slot of k, or of the empty slot where it would go (len(keys) > 0,
// and there is always an empty slot).
find :: fn(m: *Map($K, $V, $hash), k: K) -> int {
    mask := len(m.keys) - 1
    i := cast(int, hash(k) & cast(u64, mask))
    while m.used[i] && !(m.keys[i] == k) { i = (i + 1) & mask }
    return i
}

rehash :: fn(m: *Map($K, $V, $hash), n: int, k: K, v: V) -> Error {
    keys, e1 := mem.make_fill(m.alloc, n, k)
    if e1 != ok { return e1 }
    vals, e2 := mem.make_fill(m.alloc, n, v)
    if e2 != ok {
        mem.free_slice(m.alloc, keys)
        return e2
    }
    used, e3 := mem.make(bool, m.alloc, n)
    if e3 != ok {
        mem.free_slice(m.alloc, keys)
        mem.free_slice(m.alloc, vals)
        return e3
    }
    ok_ := Map(K, V, hash).{ alloc = m.alloc, keys = keys, vals = vals, used = used, count = m.count }
    for i in 0..len(m.keys) {
        if m.used[i] {
            j := find(&ok_, m.keys[i])
            ok_.keys[j] = m.keys[i]
            ok_.vals[j] = m.vals[i]
            ok_.used[j] = true
        }
    }
    release(m)
    m.* = ok_
    return ok
}

// Sets the value of k in m to v, adding k if it is not there.
//
// Errors: `OutOfMemory` (m is unchanged). Cost: amortised O(1).
pub put :: fn(m: *Map($K, $V, $hash), k: K, v: V) -> Error {
    if (m.count + 1) * 4 > len(m.keys) * 3 {
        n := 2 * len(m.keys)
        if n < 8 { n = 8 }
        err := rehash(m, n, k, v)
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

// Returns the value of k in m, or none.
//
// Pure.
pub get :: fn(m: *Map($K, $V, $hash), k: K) -> ?V {
    if m.count == 0 { return none }
    i := find(m, k)
    if !m.used[i] { return none }
    return m.vals[i]
}

// Reports whether m has the key k.
//
// Pure.
pub has :: fn(m: *Map($K, $V, $hash), k: K) -> bool {
    if m.count == 0 { return false }
    return m.used[find(m, k)]
}

// Removes k from m and reports whether it was there.
pub remove :: fn(m: *Map($K, $V, $hash), k: K) -> bool {
    if m.count == 0 { return false }
    mask := len(m.keys) - 1
    i := find(m, k)
    if !m.used[i] { return false }
    m.used[i] = false
    m.count -= 1
    j := (i + 1) & mask
    while m.used[j] {
        home := cast(int, hash(m.keys[j]) & cast(u64, mask))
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

// Returns the keys of m in a new slice from a, in an unspecified but
// deterministic order (spec std.map.order).
//
// Free the slice with `mem.free_slice`. Errors: `OutOfMemory`.
pub keys :: fn(m: *Map($K, $V, $hash), a: *Allocator) -> ([]K, Error) {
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
