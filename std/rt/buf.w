// std/rt/buf.w: growable byte buffers in memory obtained from the kernel.
// The bytes follow a static header (generation 0), so ordinary checked
// references reach them: `buf_view` views them as a slice, `buf_items`
// as a slice of records, and `buf_writer` makes a Writer that appends to
// the buffer (std/rt/report writes to those).  A view is stale once the
// buffer grows.

Buf :: struct {
    p:   uint           // the first byte (the header is at p - 16)
    n:   int
    cap: int
}

buf_reserve :: fn(b: *Buf, need: int) {
    if b.n + need <= b.cap { return }
    c := b.cap + 16
    if b.p == 0 { c = 65536 }
    while c - 16 < b.n + need { c *= 2 }
    m: uint = 0
    if b.p == 0 {
        m = map(c)
    } else {
        m = remap(b.p - 16, b.cap + 16, c)
    }
    if m == 0 { oom() }
    c = round(c, 65536)
    hset(m, 0, raw.FLAG_STATIC, cast(u64, c - 16))
    b.p = m + 16
    b.cap = c - 16
}

buf_free :: fn(b: *Buf) {
    if b.p != 0 { unmap(b.p - 16, b.cap + 16) }
    b.p = 0
    b.n = 0
    b.cap = 0
}

buf_put :: fn(b: *Buf, src: uint, n: int) {
    if n <= 0 { return }
    buf_reserve(b, n)
    mcopy(b.p + cast(uint, b.n), src, n)
    b.n += n
}

buf_byte :: fn(b: *Buf, c: u8) {
    buf_reserve(b, 1)
    st8(b.p + cast(uint, b.n), c)
    b.n += 1
}

buf_str :: fn(b: *Buf, s: string) { buf_put(b, str_addr(s), len(s)) }

buf_bytes :: fn(b: *Buf, s: []u8) { buf_put(b, slice_addr(s), len(s)) }

// Text at offset off of the static data.
buf_text :: fn(b: *Buf, st: *State, off: u64, n: u64) { buf_put(b, st.text + off, cast(int, n)) }

// The contents.
buf_view :: fn(b: *Buf) -> []u8 { return buf_items(b, u8) }

// The contents as records of type T.
buf_items :: fn(b: *Buf, $T: type) -> []T {
    r := []T.{}
    if b.n == 0 { return r }
    k := b.n / size_of(T)
    unsafe {
        r = raw.make_slice(T, raw.Block.{ addr = cast(rawptr, b.p), header = cast(rawptr, b.p - 16), size = b.cap }, k)
    }
    return r
}

// Appends record x.
buf_add :: fn(b: *Buf, x: $T) {
    buf_reserve(b, size_of(T))
    unsafe { raw.store(cast(rawptr, b.p + cast(uint, b.n)), x) }
    b.n += size_of(T)
}

buf_u64_at :: fn(b: *Buf, i: int) -> u64 { return ld64(b.p + cast(uint, 8 * i)) }

buf_set_u64 :: fn(b: *Buf, i: int, v: u64) { st64(b.p + cast(uint, 8 * i), v) }

buf_push_u64 :: fn(b: *Buf, v: u64) { buf_add(b, v) }

// A Writer appending to b.
buf_writer :: fn(b: *Buf) -> core.Writer {
    return core.Writer.{ data = to_any(b), write = buf_write, write_str = buf_write_str }
}

#tag implements("Writer.write")
buf_write :: fn(data: any, b: []u8) -> Error {
    buf_bytes(from_any(Buf, data), b)
    return ok
}

#tag implements("Writer.write_str")
buf_write_str :: fn(data: any, s: string) -> Error {
    buf_str(from_any(Buf, data), s)
    return ok
}
