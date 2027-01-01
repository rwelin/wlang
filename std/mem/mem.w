// std/mem: allocation (spec §18.4). Typed allocation through any
// `Allocator` (`new`, `make`, `grow`, `free`), and two allocators built
// on another one: an `Arena`, which frees everything at once, and a
// leak-counting `Tracking` wrapper.
//
// Errors: `OutOfMemory`.
core :: import "std/core"
raw :: import "std/raw"

// An allocation failed.
pub OutOfMemory :: core.OutOfMemory

// Bytes for n values of T; OutOfMemory if that overflows.
bytes_for :: fn(n: int, size: int) -> (int, Error) {
    total, fits := mul_checked(n, size)
    if !fits { return 0, OutOfMemory }
    return total, ok
}

// Returns a pointer to a new T from a, set to v.
//
// Free it with `free`. Errors: `OutOfMemory`.
pub new :: fn(a: *Allocator, v: $T) -> (*T, Error) {
    unsafe {
        b := a.alloc(a.data, size_of(T), align_of(T)) else return
        p := raw.make_ptr(T, b)
        p.* = v
        return p, ok
    }
}

// Returns a new slice of n zero values of T from a. T comes from the
// expected type of the slice's position (spec
// generic.infer.expected_results): `xs: []int` then `xs, err := make(a, n)`.
//
// Free it with `free_slice`. Errors: `OutOfMemory`.
pub make :: fn(a: *Allocator, n: int) -> ([]$T, Error)
    requires n >= 0
    requires is_zeroable(T)
{
    if n == 0 { return []T.{}, ok }
    size := bytes_for(n, size_of(T)) else return
    unsafe {
        b := a.alloc(a.data, size, align_of(T)) else return
        raw.fill(b.addr, 0, size)
        return raw.make_slice(T, b, n), ok
    }
}

// Returns a new slice of n copies of v from a.
//
// Free it with `free_slice`. Errors: `OutOfMemory`.
pub make_fill :: fn(a: *Allocator, n: int, v: $T) -> ([]T, Error)
    requires n >= 0
{
    if n == 0 { return []T.{}, ok }
    size := bytes_for(n, size_of(T)) else return
    s: []T = []T.{}
    unsafe {
        b := a.alloc(a.data, size, align_of(T)) else return
        s = raw.make_slice(T, b, n)
        for i in 0..n { raw.store(raw.offset(b.addr, i * size_of(T)), v) }
    }
    return s, ok
}

// Returns s grown to length n, the new elements set to fill.
//
// It grows s in place if a can resize its block (core.alloc.resize);
// otherwise it copies s into a new allocation and frees s. s must be from
// a and start its allocation, or be empty. Errors: `OutOfMemory` (s is
// then unchanged).
pub grow :: fn(a: *Allocator, s: []$T, n: int, fill: T) -> ([]T, Error)
    requires n >= len(s)
{
    if n == 0 { return []T.{}, ok }
    size := bytes_for(n, size_of(T)) else return
    r: []T = []T.{}
    unsafe {
        if resize := a.resize {
            if len(s) > 0 {
                sb := raw.slice_block(s)
                if resize(a.data, sb, size) {
                    sb.size = size
                    for i in len(s)..n { raw.store(raw.offset(sb.addr, i * size_of(T)), fill) }
                    return raw.make_slice(T, sb, n), ok
                }
            }
        }
        b := a.alloc(a.data, size, align_of(T)) else return
        k := len(s)
        if k > 0 { raw.copy(b.addr, raw.slice_block(s).addr, k * size_of(T)) }
        for i in k..n { raw.store(raw.offset(b.addr, i * size_of(T)), fill) }
        r = raw.make_slice(T, b, n)
        if k > 0 { a.free(a.data, raw.slice_block(s)) }
    }
    return r, ok
}

// Frees the value p points to, which was allocated from a (by `new`).
pub free :: fn(a: *Allocator, p: *$T) {
    unsafe { a.free(a.data, raw.block_of(p)) }
}

// Frees s, a slice allocated from a that starts its allocation (by
// `make`, `make_fill` or `grow`); an empty s is a no-op.
pub free_slice :: fn(a: *Allocator, s: []$T) {
    if len(s) == 0 { return }
    unsafe { a.free(a.data, raw.slice_block(s)) }
}

// Copies src into the start of dst.
pub copy :: fn(dst: []$T, src: []T)
    requires len(dst) >= len(src)
{
    for i in 0..len(src) { dst[i] = src[i] }
}

// An allocator that hands out blocks from large chunks and frees them all
// at once (spec mem.alloc.arena).
//
// Freeing a single block does nothing; `arena_reset` frees every block
// and keeps the chunks, `arena_release` returns the chunks to the parent.
// An Arena must not be moved or copied while an `arena_allocator` of it
// is in use.
pub Arena :: struct {
    parent:     *Allocator
    chunk_size: int
    first:      rawptr      // first chunk, or address 0
    cur:        rawptr      // chunk being filled, or address 0
    used:       int         // bytes used in cur (from its start)
}

// Each chunk has one header (the parent's). Chunk layout:
//   [0, 8)    next chunk (rawptr, 0 = none)
//   [8, 32)   the chunk's raw.Block from the parent
//   [32, ...) objects
CHUNK_HEAD :: 32

// Returns an empty Arena that takes chunks of at least chunk_size bytes
// from parent; it allocates nothing yet.
pub arena :: fn(parent: *Allocator, chunk_size: int) -> Arena
    requires chunk_size > 0
{
    return Arena.{ parent = parent, chunk_size = chunk_size }
}

is_null :: unsafe fn(p: rawptr) -> bool { return cast(uint, p) == 0 }

chunk_block :: unsafe fn(c: rawptr) -> raw.Block {
    return raw.load(raw.Block, raw.offset(c, 8))
}

arena_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    requires size >= 0 && align > 0 && align <= 4096
{
    ar := from_any(Arena, data)
    while true {
        if !is_null(ar.cur) {
            cb := chunk_block(ar.cur)
            base := cast(uint, ar.cur)
            at := (base + cast(uint, ar.used) + cast(uint, align) - 1) / cast(uint, align) * cast(uint, align)
            start := cast(int, at - base)
            if start + size <= cb.size {
                ar.used = start + size
                return raw.Block.{ addr = raw.offset(ar.cur, start), header = cb.header, size = size }, ok
            }
            // the next chunk (kept from before a reset), if any
            next := raw.load(rawptr, ar.cur)
            if !is_null(next) {
                ar.cur = next
                ar.used = CHUNK_HEAD
                continue
            }
        }
        want := max(ar.chunk_size, size + align + CHUNK_HEAD)
        cb := ar.parent.alloc(ar.parent.data, want, 16) else return
        c := cb.addr
        raw.store(c, cast(rawptr, cast(uint, 0)))
        raw.store(raw.offset(c, 8), cb)
        if is_null(ar.first) {
            ar.first = c
        } else {
            // append after the last chunk
            last := ar.cur
            if is_null(last) { last = ar.first }
            while !is_null(raw.load(rawptr, last)) { last = raw.load(rawptr, last) }
            raw.store(last, c)
        }
        ar.cur = c
        ar.used = CHUNK_HEAD
    }
}

arena_free :: unsafe fn(data: any, block: raw.Block) {
    // Nothing: memory is reclaimed by arena_reset / arena_release.
}

// Only the last block of the current chunk can change its size.
arena_resize :: unsafe fn(data: any, block: raw.Block, new_size: int) -> bool
    requires new_size >= 0
{
    ar := from_any(Arena, data)
    if is_null(ar.cur) { return false }
    start := raw.diff(block.addr, ar.cur)
    if start < CHUNK_HEAD || start + block.size != ar.used || start + new_size > chunk_block(ar.cur).size {
        return false
    }
    ar.used = start + new_size
    return true
}

// Returns the allocator of ar.
pub arena_allocator :: fn(ar: *Arena) -> Allocator {
    return Allocator.{ data = to_any(ar), alloc = arena_alloc, free = arena_free, resize = arena_resize }
}

// Frees every block of ar at once: every pointer into the arena becomes
// stale, and the chunks are reused.
pub arena_reset :: fn(ar: *Arena) {
    unsafe {
        c := ar.first
        while !is_null(c) {
            live := raw.bump_gen(chunk_block(c).header)
            assert(live, "arena chunk ran out of generations")
            c = raw.load(rawptr, c)
        }
        ar.cur = ar.first
    }
    ar.used = CHUNK_HEAD
}

// Returns all chunks of ar to its parent; ar is then empty and may be
// used again.
pub arena_release :: fn(ar: *Arena) {
    unsafe {
        c := ar.first
        while !is_null(c) {
            next := raw.load(rawptr, c)
            ar.parent.free(ar.parent.data, chunk_block(c))
            c = next
        }
        ar.first = cast(rawptr, cast(uint, 0))
        ar.cur = ar.first
    }
    ar.used = 0
}

// A leak-counting allocator: it allocates from its parent and counts the
// blocks and bytes allocated through it and not yet freed (spec §18.4,
// §19).
pub Tracking :: struct {
    parent: *Allocator
    blocks: int
    bytes:  int
}

// Returns a Tracking allocator over parent, with nothing counted.
pub tracking :: fn(parent: *Allocator) -> Tracking {
    return Tracking.{ parent = parent }
}

// Each block is preceded by a 16-byte record of its padding and size
// (at addr - 16 and addr - 8), because free may be given a shorter size
// than alloc returned (mem.alloc.free_size): str.finish and list.take
// return a prefix of their block.
//
//   parent block: [ ... pad ... | pad | size | payload (size bytes) ]
//                 ^b.addr             ^addr-16 ^addr = b.addr + pad
//
// pad is max(align, 16), so addr keeps align and the record fits.
tracking_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    requires size >= 0 && align > 0
{
    t := from_any(Tracking, data)
    pad := max(align, 16)
    total, fits := add_checked(size, pad)
    if !fits { return raw.Block.{}, OutOfMemory }
    b := t.parent.alloc(t.parent.data, total, max(align, 8)) else return
    addr := raw.offset(b.addr, pad)
    raw.store(raw.offset(addr, -16), pad)
    raw.store(raw.offset(addr, -8), size)
    t.blocks += 1
    t.bytes += size
    return raw.Block.{ addr = addr, header = b.header, size = size }, ok
}

tracking_free :: unsafe fn(data: any, block: raw.Block) {
    t := from_any(Tracking, data)
    pad := raw.load(int, raw.offset(block.addr, -16))
    size := raw.load(int, raw.offset(block.addr, -8))
    t.parent.free(t.parent.data, raw.Block.{ addr = raw.offset(block.addr, -pad), header = block.header, size = size + pad })
    t.blocks -= 1
    t.bytes -= size
}

// Returns the allocator of t.
pub tracking_allocator :: fn(t: *Tracking) -> Allocator {
    return Allocator.{ data = to_any(t), alloc = tracking_alloc, free = tracking_free }
}

// Returns the number of blocks allocated through t and not yet freed.
pub live_blocks :: fn(t: *Tracking) -> int { return t.blocks }
// Returns the number of bytes in the blocks allocated through t and not
// yet freed.
pub live_bytes :: fn(t: *Tracking) -> int { return t.bytes }
