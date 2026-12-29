// std/rt/buf.w: growable byte buffers in memory obtained from the kernel
// (no header: the runtime reads and writes them with raw access only).

Buf :: struct {
    p:   uint
    n:   int
    cap: int
}

buf_reserve :: fn(b: *Buf, need: int) {
    if b.n + need <= b.cap { return }
    c := b.cap
    if c == 0 { c = 65536 }
    while c < b.n + need { c *= 2 }
    if b.p == 0 {
        b.p = map(c)
    } else {
        b.p = remap(b.p, b.cap, c)
    }
    if b.p == 0 { oom() }
    b.cap = round(c, 65536)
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

buf_uint :: fn(b: *Buf, x: u64) {
    t: [24]u8
    i := 24
    y := x
    while true {
        i -= 1
        t[i] = truncate(u8, y % 10) + '0'
        y /= 10
        if y == 0 { break }
    }
    buf_bytes(b, t[i..])
}

buf_int :: fn(b: *Buf, x: i64) {
    if x < 0 {
        buf_byte(b, '-')
        buf_uint(b, 0 -% bitcast(u64, x))
        return
    }
    buf_uint(b, bitcast(u64, x))
}

buf_u64 :: fn(b: *Buf, x: u64, sgn: bool) {
    if sgn { buf_int(b, bitcast(i64, x)) } else { buf_uint(b, x) }
}

// Text at offset off of the static data.
buf_text :: fn(b: *Buf, st: *State, off: u64, n: u64) { buf_put(b, st.text + off, cast(int, n)) }

buf_u64_at :: fn(b: *Buf, i: int) -> u64 { return ld64(b.p + cast(uint, 8 * i)) }

buf_set_u64 :: fn(b: *Buf, i: int, v: u64) { st64(b.p + cast(uint, 8 * i), v) }

buf_push_u64 :: fn(b: *Buf, v: u64) {
    buf_reserve(b, 8)
    st64(b.p + cast(uint, b.n), v)
    b.n += 8
}

// The contents as a string in host memory (empty: "").
buf_string :: fn(st: *State, b: *Buf) -> string { return host_string(st, b.p, b.n) }
