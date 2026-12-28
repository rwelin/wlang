// std/mem (spec §18.4). The generic functions are STAGE-0 STUBS until generics are instantiated (stage 3b).
core :: import "std/core"
raw :: import "std/raw"

pub OutOfMemory :: core.OutOfMemory

pub new :: fn(a: *Allocator, v: $T) -> (*T, Error) { panic("std stub: mem.new") }
pub make :: fn($T: type, a: *Allocator, n: int) -> ([]T, Error)
    requires n >= 0
    requires is_zeroable(T)
{
    panic("std stub: mem.make")
}
pub make_fill :: fn(a: *Allocator, n: int, v: $T) -> ([]T, Error)
    requires n >= 0
{
    panic("std stub: mem.make_fill")
}
pub grow :: fn(a: *Allocator, s: []$T, n: int, fill: T) -> ([]T, Error)
    requires n >= len(s)
{
    panic("std stub: mem.grow")
}
pub free       :: fn(a: *Allocator, p: *$T) { panic("std stub: mem.free") }
pub free_slice :: fn(a: *Allocator, s: []$T) { panic("std stub: mem.free_slice") }
pub copy :: fn(dst: []$T, src: []T)
    requires len(dst) >= len(src)
{
    panic("std stub: mem.copy")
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

pub arena_allocator :: fn(ar: *Arena) -> Allocator {
    return Allocator.{ data = to_any(ar), alloc = arena_alloc, free = arena_free }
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
