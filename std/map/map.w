// std/map: a hash map Map(K, V) with open addressing and linear probing
// (stage-0 API, see std/README.md).  Keys are compared with ==; the hash
// function is a compile-time parameter of the type (hash_int and
// hash_string are provided), so lookups stay pure.
mem :: import "std/mem"

pub Map :: fn($K: type, $V: type, $hash: fn(k: K) -> u64) -> type {
    return struct {
        alloc: *Allocator
        keys:  []K
        vals:  []V
        used:  []bool
        count: int
    }
}

pub init :: fn($K: type, $V: type, $hash: fn(k: K) -> u64, a: *Allocator) -> Map(K, V, hash) {
    return Map(K, V, hash).{ alloc = a }
}

pub release :: fn(m: *Map($K, $V, $hash)) {
    mem.free_slice(m.alloc, m.keys)
    mem.free_slice(m.alloc, m.vals)
    mem.free_slice(m.alloc, m.used)
    m.keys = .{}
    m.vals = .{}
    m.used = .{}
    m.count = 0
}

pub count :: fn(m: *Map($K, $V, $hash)) -> int { return m.count }

pub hash_int :: fn(k: int) -> u64 {
    x := cast(u64, k)
    x = (x ^ (x >> 33)) *% 0xff51afd7ed558ccd
    x = (x ^ (x >> 33)) *% 0xc4ceb9fe1a85ec53
    return x ^ (x >> 33)
}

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

pub get :: fn(m: *Map($K, $V, $hash), k: K) -> ?V {
    if m.count == 0 { return none }
    i := find(m, k)
    if !m.used[i] { return none }
    return m.vals[i]
}

pub has :: fn(m: *Map($K, $V, $hash), k: K) -> bool {
    if m.count == 0 { return false }
    return m.used[find(m, k)]
}

// Removes k (backward-shift deletion); returns whether it was present.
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

// The keys, in slot order, in a new slice from a.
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

test "int keys" (sys: *System) {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)
    m := init(int, int, hash_int, &a)
    for i in 0..1000 {
        err := put(&m, i * 7, i)
        assert(err == ok)
    }
    assert(count(&m) == 1000 && unwrap(get(&m, 700)) == 100 && get(&m, 701) == none)
    for i in 0..500 {
        was := remove(&m, i * 14)
        assert(was)
    }
    again := remove(&m, 14)
    assert(count(&m) == 500 && !has(&m, 14) && has(&m, 7) && !again)
    for i in 0..1000 { assert(has(&m, i * 7) == (i % 2 == 1)) }
    ks, err := keys(&m, &a)
    assert(err == ok && len(ks) == 500)
    mem.free_slice(&a, ks)
    release(&m)
    assert(mem.live_blocks(&tr) == 0)
}

test "string keys" (sys: *System) {
    m := init(string, f64, hash_string, sys.alloc)
    defer release(&m)
    e1 := put(&m, "pi", 3.14)
    e2 := put(&m, "e", 2.72)
    e3 := put(&m, "pi", 3.14159)
    assert(e1 == ok && e2 == ok && e3 == ok)
    assert(count(&m) == 2 && unwrap(get(&m, "pi")) == 3.14159 && get(&m, "tau") == none)
}
