// vec: growable arrays with public storage (the compiler's basic container).
//
// A Vec(T) is plain data: `items[0..n]` are the elements, `len(items)` is the
// capacity.  The zero value is an empty vector.  Unlike std/list, the
// allocator is passed to each growing call instead of being stored, so
// structs holding vectors stay zeroable, and the fields are public so hot
// loops index `v.items[i]` directly.  Element types must be zeroable (new
// storage is zeroed and grown with a block copy; use std/list otherwise).
// Out of memory is fatal for the compiler (it panics).
mem :: import "std/mem"
raw :: import "std/raw"

pub Vec :: fn($T: type) -> type {
    return struct {
        pub items: []T      // storage; items[..n] are the elements
        pub n:     int
    }
}

// Appends x, growing the storage (doubling) when it is full.
pub push :: fn(v: *Vec($T), a: *Allocator, x: T) {
    if v.n == len(v.items) { reserve(v, a, v.n + 1) }
    v.items[v.n] = x
    v.n += 1
}

// Makes the capacity at least `need` (at least doubling it when it grows).
// New slots are zero (element types must be zeroable).
pub reserve :: fn(v: *Vec($T), a: *Allocator, need: int)
    requires is_zeroable(T)
{
    if need <= len(v.items) { return }
    cap := 2 * len(v.items)
    if cap < 8 { cap = 8 }
    if cap < need { cap = need }
    nb := make(T, a, cap)
    if v.n > 0 {
        unsafe { raw.copy(raw.slice_block(nb).addr, raw.slice_block(v.items).addr, v.n * size_of(T)) }
    }
    mem.free_slice(a, v.items)
    v.items = nb
}

// The elements as a slice (stale once the vector grows or is freed).
pub view :: fn(v: *Vec($T)) -> []T { return v.items[..v.n] }

pub pop :: fn(v: *Vec($T)) -> T
    requires v.n > 0
{
    v.n -= 1
    return v.items[v.n]
}

pub clear :: fn(v: *Vec($T)) { v.n = 0 }

pub free :: fn(v: *Vec($T), a: *Allocator) {
    mem.free_slice(a, v.items)
    v.items = v.items[..0]
    v.n = 0
}

// A zeroed slice of n elements (n >= 0); empty for n == 0.
pub make :: fn($T: type, a: *Allocator, n: int) -> []T
    requires n >= 0
    requires is_zeroable(T)
{
    s: []T
    s, err := mem.make(a, n)
    if err != ok { panic("out of memory") }
    return s
}

// Frees a slice made by `make` (empty slices are a no-op).
pub free_slice :: fn(a: *Allocator, s: []$T) { mem.free_slice(a, s) }

test "push, view, pop, free" (sys: *System) {
    v: Vec(int)
    for i in 0..100 { push(&v, sys.alloc, i * 3) }
    assert(v.n == 100 && v.items[99] == 297 && len(view(&v)) == 100)
    x := pop(&v)
    assert(x == 297 && v.n == 99)
    clear(&v)
    assert(v.n == 0 && len(v.items) >= 100)
    free(&v, sys.alloc)
    assert(len(v.items) == 0)
}

// ---- byte vectors -------------------------------------------------------------------------

// Appends the bytes b.
pub push_bytes :: fn(v: *Vec(u8), a: *Allocator, b: []u8) {
    if len(b) == 0 { return }
    if v.n + len(b) > len(v.items) { reserve(v, a, v.n + len(b)) }
    unsafe { raw.copy(raw.slice_block(v.items[v.n..]).addr, raw.slice_block(b).addr, len(b)) }
    v.n += len(b)
}

// Appends the bytes of s.
pub push_str :: fn(v: *Vec(u8), a: *Allocator, s: string) {
    if len(s) == 0 { return }
    b := []u8.{}
    unsafe { b = raw.make_slice(u8, raw.string_block(s), len(s)) }
    push_bytes(v, a, b)
}

// Appends the decimal digits of x.
pub push_dec :: fn(v: *Vec(u8), a: *Allocator, x: u64) {
    d: [20]u8
    i := 20
    y := x
    while true {
        i -= 1
        d[i] = truncate(u8, y % 10) + '0'
        y /= 10
        if y == 0 { break }
    }
    push_bytes(v, a, d[i..])
}

// Appends x in decimal, with a '-' if negative.
pub push_int :: fn(v: *Vec(u8), a: *Allocator, x: i64) {
    if x < 0 {
        push(v, a, '-')
        push_dec(v, a, 0 -% bitcast(u64, x))
        return
    }
    push_dec(v, a, cast(u64, x))
}
