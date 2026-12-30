// std/mem (spec §18.4).
core :: import "std/core"
raw :: import "std/raw"

pub OutOfMemory :: core.OutOfMemory

// Bytes for n values of T; OutOfMemory if that overflows.
bytes_for :: fn(n: int, size: int) -> (int, Error) {
    total, fits := mul_checked(n, size)
    if !fits { return 0, OutOfMemory }
    return total, ok
}

pub new :: fn(a: *Allocator, v: $T) -> (*T, Error) {
    unsafe {
        b, err := a.alloc(a.data, size_of(T), align_of(T))
        if err != ok { return _, err }
        p := raw.make_ptr(T, b)
        p.* = v
        return p, ok
    }
}

pub make :: fn($T: type, a: *Allocator, n: int) -> ([]T, Error)
    requires n >= 0
    requires is_zeroable(T)
{
    if n == 0 { return []T.{}, ok }
    size, serr := bytes_for(n, size_of(T))
    if serr != ok { return _, serr }
    unsafe {
        b, err := a.alloc(a.data, size, align_of(T))
        if err != ok { return _, err }
        raw.fill(b.addr, 0, size)
        return raw.make_slice(T, b, n), ok
    }
}

pub make_fill :: fn(a: *Allocator, n: int, v: $T) -> ([]T, Error)
    requires n >= 0
{
    if n == 0 { return []T.{}, ok }
    size, serr := bytes_for(n, size_of(T))
    if serr != ok { return _, serr }
    s: []T = []T.{}
    unsafe {
        b, err := a.alloc(a.data, size, align_of(T))
        if err != ok { return _, err }
        s = raw.make_slice(T, b, n)
        for i in 0..n { raw.store(raw.offset(b.addr, i * size_of(T)), v) }
    }
    return s, ok
}

// s grown to length n, the rest filled: in place if the allocator can
// resize s's block (core.alloc.resize), else a new allocation with s copied
// and s freed on success.
pub grow :: fn(a: *Allocator, s: []$T, n: int, fill: T) -> ([]T, Error)
    requires n >= len(s)
{
    if n == 0 { return []T.{}, ok }
    size, serr := bytes_for(n, size_of(T))
    if serr != ok { return _, serr }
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
        b, err := a.alloc(a.data, size, align_of(T))
        if err != ok { return _, err }
        k := len(s)
        if k > 0 { raw.copy(b.addr, raw.slice_block(s).addr, k * size_of(T)) }
        for i in k..n { raw.store(raw.offset(b.addr, i * size_of(T)), fill) }
        r = raw.make_slice(T, b, n)
        if k > 0 { a.free(a.data, raw.slice_block(s)) }
    }
    return r, ok
}

pub free :: fn(a: *Allocator, p: *$T) {
    unsafe { a.free(a.data, raw.block_of(p)) }
}

// s must start its allocation; an empty s is a no-op.
pub free_slice :: fn(a: *Allocator, s: []$T) {
    if len(s) == 0 { return }
    unsafe { a.free(a.data, raw.slice_block(s)) }
}

pub copy :: fn(dst: []$T, src: []T)
    requires len(dst) >= len(src)
{
    for i in 0..len(src) { dst[i] = src[i] }
}

// An arena hands out interior blocks of chunks obtained from its parent;
// each chunk has one header (the parent's).  Chunk layout:
//   [0, 8)    next chunk (rawptr, 0 = none)
//   [8, 32)   the chunk's raw.Block from the parent
//   [32, ...) objects
pub Arena :: struct {
    parent:     *Allocator
    chunk_size: int
    first:      rawptr      // first chunk, or address 0
    cur:        rawptr      // chunk being filled, or address 0
    used:       int         // bytes used in cur (from its start)
}

CHUNK_HEAD :: 32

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
        cb, err := ar.parent.alloc(ar.parent.data, want, 16)
        if err != ok { return _, err }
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

pub arena_allocator :: fn(ar: *Arena) -> Allocator {
    return Allocator.{ data = to_any(ar), alloc = arena_alloc, free = arena_free, resize = arena_resize }
}

// Invalidates every pointer into the arena; the chunks are reused.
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

// Returns all chunks to the parent.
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

// A leak-checking wrapper around another allocator: counts the blocks and
// bytes allocated through it and not yet freed (spec §18.4, §19).
pub Tracking :: struct {
    parent: *Allocator
    blocks: int
    bytes:  int
}

pub tracking :: fn(parent: *Allocator) -> Tracking {
    return Tracking.{ parent = parent }
}

tracking_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    requires size >= 0 && align > 0
{
    t := from_any(Tracking, data)
    b, err := t.parent.alloc(t.parent.data, size, align)
    if err != ok { return _, err }
    t.blocks += 1
    t.bytes += b.size
    return b, ok
}

tracking_free :: unsafe fn(data: any, block: raw.Block) {
    t := from_any(Tracking, data)
    t.parent.free(t.parent.data, block)
    t.blocks -= 1
    t.bytes -= block.size
}

pub tracking_allocator :: fn(t: *Tracking) -> Allocator {
    return Allocator.{ data = to_any(t), alloc = tracking_alloc, free = tracking_free }
}

pub live_blocks :: fn(t: *Tracking) -> int { return t.blocks }
pub live_bytes :: fn(t: *Tracking) -> int { return t.bytes }

test "make, grow and free through a tracking allocator" (sys: *System) {
    tr := tracking(sys.alloc)
    a := tracking_allocator(&tr)
    xs, err := make(int, &a, 4)
    assert(err == ok && len(xs) == 4 && xs[3] == 0)
    assert(live_blocks(&tr) == 1 && live_bytes(&tr) >= 32)
    ys, e2 := grow(&a, xs, 6, 9)
    assert(e2 == ok && len(ys) == 6 && ys[5] == 9 && live_blocks(&tr) == 1)
    p, e3 := new(&a, 7)
    assert(e3 == ok && p.* == 7 && live_blocks(&tr) == 2)
    free(&a, p)
    zs, e4 := make_fill(&a, 3, "z")
    assert(e4 == ok && zs[2] == "z")
    copy(ys, xs[..0])
    free_slice(&a, zs)
    free_slice(&a, ys)
    assert(live_blocks(&tr) == 0 && live_bytes(&tr) == 0)
}

test "arena" (sys: *System) {
    ar := arena(sys.alloc, 256)
    a := arena_allocator(&ar)
    for i in 0..100 {
        p, err := new(&a, i)
        assert(err == ok && p.* == i)
    }
    arena_release(&ar)
}

test "arena grows the last block in place" (sys: *System) {
    ar := arena(sys.alloc, 4096)
    a := arena_allocator(&ar)
    s, err := make(u32, &a, 4)
    assert(err == ok)
    for i in 0..4 { s[i] = cast(u32, i) }
    g, err2 := grow(&a, s, 100, 7)
    assert(err2 == ok && len(g) == 100 && g[3] == 3 && g[4] == 7 && g[99] == 7)
    unsafe { assert(raw.slice_block(g).addr == raw.slice_block(s).addr) }
    // no longer the last block: a copy
    other, err3 := make(u8, &a, 1)
    assert(err3 == ok && len(other) == 1)
    h, err4 := grow(&a, g, 200, 9)
    assert(err4 == ok && h[99] == 7 && h[100] == 9)
    unsafe { assert(raw.slice_block(h).addr != raw.slice_block(g).addr) }
    arena_release(&ar)
}
