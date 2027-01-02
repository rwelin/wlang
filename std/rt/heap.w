// std/rt/heap.w: the runtime heap (core.alloc.runtime, design.md §13.1).
//
// A block is [meta 64][header 16][payload], carved from 4 MiB chunks
// obtained from the kernel (larger blocks get their own mapping).  Size
// classes of 16 bytes up to 2 KiB, then powers of two from 4 KiB; a freed
// block keeps its header (with the bumped generation) and goes to its
// class's free list; retired and over-aligned blocks are never reused.
// Memory is never returned to the platform, so every header stays
// readable; the set of every header made (hs) lets `free` recognise the
// heap's blocks before it reads their meta.
//
// Meta: prev @0, next @8 (live list of the test allocator, or the free
// list), payload @16, cap @24, seq @32, req @40, site u32 @48, owner u32
// @52, class u32 @56, live u32 @60.

META  : uint : 64
NOCLS : u32 : 0xFFFF
CHUNK : uint : 0x40_0000

hset :: fn(h: uint, gen: u32, flags: u32, size: u64) {
    st32(h, gen)
    st32(h + 4, flags)
    st64(h + 8, size)
}

size_class :: fn(n: int) -> (u32, int) {
    if n <= 2048 {
        cap := (n + 15) / 16 * 16
        if n == 0 { cap = 16 }
        return cast(u32, cap / 16 - 1), cap
    }
    c: u32 = 128
    s := 4096
    while s < n {
        s *= 2
        c += 1
    }
    return c, s
}

// ---- the header set (open addressing over the headers' addresses) --------------------------

hs_slot :: fn(st: *State, h: uint) -> uint {
    m := cast(uint, st.hs_cap - 1)
    i := (h >> 4) *% 2654435761 & m
    while true {
        x := cast(uint, ld64(st.hs + 8 * i))
        if x == 0 || x == h { break }
        i = (i + 1) & m
    }
    return st.hs + 8 * i
}

hs_add :: fn(st: *State, h: uint) {
    if 2 * (st.hs_n + 1) > st.hs_cap {
        old := st.hs
        oc := st.hs_cap
        nc := 1024
        if oc > 0 { nc = 2 * oc }
        t := map(8 * nc)
        if t == 0 { oom() }
        st.hs = t
        st.hs_cap = nc
        for j in 0..oc {
            x := ld64(old + cast(uint, 8 * j))
            if x != 0 { st64(hs_slot(st, cast(uint, x)), x) }
        }
        if oc > 0 { unmap(old, 8 * oc) }
    }
    st64(hs_slot(st, h), cast(u64, h))
    st.hs_n += 1
}

hs_has :: fn(st: *State, h: uint) -> bool {
    return st.hs_cap > 0 && ld64(hs_slot(st, h)) != 0
}

// ---- blocks ------------------------------------------------------------------------------------

// n bytes (16-aligned) of fresh memory from the current chunk.
carve :: fn(st: *State, n: int) -> uint {
    if n > cast(int, CHUNK / 4) {
        p := map(n)
        return p
    }
    if st.chunk == 0 || st.chunk_end - st.chunk < cast(uint, n) {
        p := map(cast(int, CHUNK))
        if p == 0 { return 0 }
        st.chunk = p
        st.chunk_end = p + CHUNK
    }
    p := st.chunk
    st.chunk += cast(uint, n)
    return p
}

// A block of size bytes aligned to al (a power of two <= 4096); its meta, or 0.
heap_alloc :: fn(st: *State, size: int, al: int, owner: u32) -> uint {
    if size > 0xFFFF_FFFF - 17 - al { return 0 }
    b: uint = 0
    h: uint = 0
    c := NOCLS
    reused := false
    if al <= 16 {
        cls, cap := size_class(size)
        c = cls
        b = st.freel[cast(int, c)]
        if b != 0 {
            st.freel[cast(int, c)] = cast(uint, ld64(b + 8))
            h = b + META
            reused = true
        } else {
            b = carve(st, cast(int, META) + 16 + cap)
            if b == 0 { return 0 }
            h = b + META
            st64(b + 16, cast(u64, h + 16))
            st64(b + 24, cast(u64, cap))
        }
    } else {
        b = carve(st, round(cast(int, META) + 16 + al + size, 16))
        if b == 0 { return 0 }
        h = b + META
        a := cast(uint, al)
        pl := (h + 16 + a - 1) / a * a
        st64(b + 16, cast(u64, pl))
        st64(b + 24, 0)
    }
    if !reused {
        hset(h, 1, 0, 0)
        hs_add(st, h)
    }
    st32(b + 56, c)
    st32(b + 52, owner)
    st32(b + 60, 1)
    st64(b + 32, st.seq)
    st.seq += 1
    st64(b + 40, cast(u64, size))
    st64(b, 0)
    st64(b + 8, 0)
    pl := cast(uint, ld64(b + 16))
    hset(h, ld32(h), 0, cast(u64, pl - h - 16) + cast(u64, size))
    if owner == 2 {
        st32(b + 48, user_site(st, fp()))
        st64(b, cast(u64, st.live_last))
        if st.live_last != 0 { st64(st.live_last + 8, cast(u64, b)) } else { st.live_first = b }
        st.live_last = b
    }
    return b
}

heap_free :: fn(st: *State, b: uint) {
    h := b + META
    g := ld32(h)
    if g != raw.GEN_RETIRED { g += 1 }
    st32(h, g)
    st32(b + 60, 0)
    if ld32(b + 52) == 2 {
        prev := cast(uint, ld64(b))
        next := cast(uint, ld64(b + 8))
        if prev != 0 { st64(prev + 8, cast(u64, next)) } else { st.live_first = next }
        if next != 0 { st64(next, cast(u64, prev)) } else { st.live_last = prev }
    }
    st64(b, 0)
    st64(b + 8, 0)
    c := ld32(b + 56)
    if g != raw.GEN_RETIRED && c != NOCLS {
        st64(b + 8, cast(u64, st.freel[cast(int, c)]))
        st.freel[cast(int, c)] = b
    }
}

// The kind of host object of capability data d (0 for none).
Host :: struct {
    kind: u32
    arg:  u32
}

host_arg :: fn(d: any) -> u32 { return from_any(Host, d).arg }

#tag implements("Allocator.alloc")
rt_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error) {
    if align <= 0 || align > 4096 || align & (align - 1) != 0 || size < 0 { return raw.Block.{}, core.InvalidArgument }
    if size > 0xFFFF_FFFF { return raw.Block.{}, core.OutOfMemory }
    st := state()
    b := heap_alloc(st, size, align, host_arg(data))
    if b == 0 { return raw.Block.{}, core.OutOfMemory }
    return raw.Block.{ addr = cast(rawptr, ld64(b + 16)), header = cast(rawptr, b + META), size = size }, ok
}

rt_free :: unsafe fn(data: any, blk: raw.Block) {
    st := state()
    h := cast(uint, blk.header)
    flags := ld32(h + 4)
    b := h - META
    // the checks are cheap; the caller's site (os.w call_site) is only
    // looked up for a report
    if flags & (raw.FLAG_STATIC | raw.FLAG_FRAME) != 0 || !hs_has(st, h) || ld32(b + 60) != 1 ||
       ld32(b + 52) != host_arg(data) || cast(uint, blk.addr) != cast(uint, ld64(b + 16)) {
        k := call_site(st, fp())
        if flags & raw.FLAG_STATIC != 0 { trap_badfree(st, k, .static_data, 0) }
        if flags & raw.FLAG_FRAME != 0 { trap_badfree(st, k, .local, 0) }
        if !hs_has(st, h) { trap_badfree(st, k, .foreign, 0) }
        if ld32(b + 60) == 0 { trap_badfree(st, k, .double, ld32(h)) }
        if ld32(b + 52) != host_arg(data) { trap_badfree(st, k, .foreign, 0) }
        trap_badfree(st, k, .interior, 0)
    }
    heap_free(st, b)
}
