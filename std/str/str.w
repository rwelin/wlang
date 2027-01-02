// std/str: strings (spec §18.4). A `string` is an immutable view of valid
// UTF-8 bytes; this module converts between strings and bytes, copies,
// compares, searches, splits and decodes them, parses numbers, and builds
// new strings with a `Builder`.
//
// Errors: `InvalidUtf8` when bytes are not UTF-8; `InvalidData` when a
// number is malformed and `LimitExceeded` when it is out of range; each
// with a `Detail`, the byte offset where the input is wrong. `OutOfMemory`.
raw :: import "std/raw"
core :: import "std/core"

// Bytes are not valid UTF-8.
pub InvalidUtf8 :: core.InvalidUtf8
// A number to parse is malformed.
pub InvalidData :: core.InvalidData
// A number to parse does not fit its type.
pub LimitExceeded :: core.LimitExceeded
// A sink of bytes (`core.Writer`), for `show`.
pub Writer :: core.Writer

// Where the input is wrong: the detail of every error of this module but
// `OutOfMemory` (spec std.str.detail).
#tag core.shown_by(Detail, show)
pub Detail :: struct {
    pub offset: int         // byte offset in the input (see the function)
    pub expected: string    // what the input should have had there, or "" (a static text)
}

// Writes err and its detail to w as "byte OFFSET: MSG", for example
// "byte 3: invalid UTF-8", or as "byte OFFSET: expected EXPECTED" when
// d.expected is not "" (spec std.str.detail).
//
// No newline is written. Errors: the writer's.
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error {
    buf: [20]u8
    n := format_int(&buf, cast(i64, d.offset))
    e := w.write_str(w.data, "byte ")
    if e == ok { e = w.write(w.data, buf[20 - n..]) }
    if e == ok && len(d.expected) > 0 {
        e = w.write_str(w.data, ": expected ")
        if e == ok { e = w.write_str(w.data, d.expected) }
        return e
    }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

// The offset of the first sequence of b that is not valid UTF-8 (overlong
// forms, surrogates, values > U+10FFFF, truncated), or -1.
utf8_error :: fn(b: []u8) -> int {
    bad, _ := utf8_scan(b)
    return bad
}

// utf8_error's offset, and whether the sequence there is valid as far as
// it goes and only cut short by the end of b.
utf8_scan :: fn(b: []u8) -> (int, bool) {
    i := 0
    n := len(b)
    while i < n {
        c := b[i]
        if c < 0x80 {
            i += 1
            continue
        }
        need := 0
        lo: u8 = 0x80
        hi: u8 = 0xBF
        if c >= 0xC2 && c <= 0xDF {
            need = 1
        } else if c >= 0xE0 && c <= 0xEF {
            need = 2
            if c == 0xE0 { lo = 0xA0 }
            if c == 0xED { hi = 0x9F }
        } else if c >= 0xF0 && c <= 0xF4 {
            need = 3
            if c == 0xF0 { lo = 0x90 }
            if c == 0xF4 { hi = 0x8F }
        } else {
            return i, false
        }
        for k in 1..need + 1 {
            if i + k >= n { return i, true }
            d := b[i + k]
            if k == 1 {
                if d < lo || d > hi { return i, false }
            } else if d < 0x80 || d > 0xBF {
                return i, false
            }
        }
        i += need + 1
    }
    return -1, false
}

// A new allocation holding a copy of the n bytes at src.
copy_out :: fn(a: *Allocator, src: rawptr, n: int) -> (raw.Block, Error)
    requires n > 0
{
    b := raw.Block.{}
    err := ok
    unsafe {
        b, err = a.alloc(a.data, n, 1)
        if err == ok { raw.copy(b.addr, src, n) }
    }
    return b, err
}

// Returns a copy of b as a string, in a new allocation from a.
//
// Free the result with `free`. Errors: `InvalidUtf8` if b is not UTF-8,
// with the offset of the first invalid sequence; `OutOfMemory`.
pub from_bytes :: fn(a: *Allocator, b: []u8) -> (string, Error(Detail)) {
    bad := utf8_error(b)
    if bad >= 0 { return _, InvalidUtf8, Detail.{ offset = bad } }
    if len(b) == 0 { return "", ok }
    src := raw.Block.{}
    unsafe { src = raw.slice_block(b) }
    blk := copy_out(a, src.addr, len(b)) else return
    s := ""
    unsafe { s = raw.make_string(blk, len(b)) }
    return s, ok
}

// Returns b viewed as a string, without a copy.
//
// The view is valid while b is, and b must not be changed while it is
// viewed (hence unsafe). Errors: `InvalidUtf8` as for `from_bytes`.
pub view_bytes :: unsafe fn(b: []u8) -> (string, Error(Detail)) {
    bad := utf8_error(b)
    if bad >= 0 { return _, InvalidUtf8, Detail.{ offset = bad } }
    if len(b) == 0 { return "", ok }
    return raw.make_string(raw.slice_block(b), len(b)), ok
}

// Returns a copy of the bytes of s, in a new allocation from a.
//
// Free the result with `mem.free_slice`. Errors: `OutOfMemory`.
pub to_bytes :: fn(a: *Allocator, s: string) -> ([]u8, Error) {
    if len(s) == 0 {
        e: []u8
        return e, ok
    }
    src := raw.Block.{}
    unsafe { src = raw.string_block(s) }
    blk := copy_out(a, src.addr, len(s)) else return
    r: []u8
    unsafe { r = raw.make_slice(u8, blk, len(s)) }
    return r, ok
}

// Returns a copy of s, in a new allocation from a.
//
// Free the result with `free`. Errors: `OutOfMemory`.
pub clone :: fn(a: *Allocator, s: string) -> (string, Error) {
    if len(s) == 0 { return "", ok }
    src := raw.Block.{}
    unsafe { src = raw.string_block(s) }
    blk := copy_out(a, src.addr, len(s)) else return
    r := ""
    unsafe { r = raw.make_string(blk, len(s)) }
    return r, ok
}

// Frees s, a string allocated from a (by `clone`, `from_bytes` or
// `finish`); the empty string is a no-op.
pub free :: fn(a: *Allocator, s: string) {
    if len(s) == 0 { return }
    _ = s[0]                    // traps (stale) if s was already freed
    unsafe { a.free(a.data, raw.string_block(s)) }
}

// Compares x and y byte by byte: a negative number if x sorts first, 0
// if they are equal, a positive one if y sorts first.
//
// Pure.
pub compare :: fn(x: string, y: string) -> int {
    n := min(len(x), len(y))
    for i in 0..n {
        if x[i] != y[i] {
            if x[i] < y[i] { return -1 }
            return 1
        }
    }
    if len(x) < len(y) { return -1 }
    if len(x) > len(y) { return 1 }
    return 0
}

// Returns the byte offset of the first occurrence of sub in s, or none.
//
// Cost: O(len(s) * len(sub)). Pure.
pub find :: fn(s: string, sub: string) -> ?int {
    for i in 0..len(s) - len(sub) + 1 {
        if at(s, i, sub) { return i }
    }
    return none
}

// Reports whether s begins with prefix.
//
// Pure.
pub starts_with :: fn(s: string, prefix: string) -> bool {
    if len(prefix) > len(s) { return false }
    for i in 0..len(prefix) {
        if s[i] != prefix[i] { return false }
    }
    return true
}

// Returns the code point that starts at byte i of s and its size in bytes
// (U+FFFD and 1 if i is inside a code point).
//
// Pure.
pub decode :: fn(s: string, i: int) -> (r: rune, size: int)
    requires 0 <= i && i < len(s)
{
    c := cast(int, s[i])
    if c < 0x80 { return cast(rune, c), 1 }
    need := 0
    v := 0
    if c >= 0xF0 {
        need = 3
        v = c & 0x07
    } else if c >= 0xE0 {
        need = 2
        v = c & 0x0F
    } else if c >= 0xC0 {
        need = 1
        v = c & 0x1F
    } else {
        return '\u{FFFD}', 1
    }
    for k in 1..need + 1 {
        v = (v << 6) | (cast(int, s[i + k]) & 0x3F)
    }
    return cast(rune, v), need + 1
}

// Builds a string piece by piece, in memory from its allocator.
//
// Make one with `builder`; `finish` hands the string over, and
// `builder_release` frees what is left.
pub Builder :: struct {
    alloc: *Allocator
    buf:   []u8         // the whole allocation (capacity = len(buf))
    n:     int          // bytes used
    pend:  int          // the last pend bytes: a sequence `write` left incomplete
}

// Returns an empty Builder that allocates from a; it allocates nothing yet.
pub builder :: fn(a: *Allocator) -> Builder { return Builder.{ alloc = a } }

// Makes room for k more bytes.
reserve :: fn(b: *Builder, k: int) -> Error {
    if b.n + k <= len(b.buf) { return ok }
    cap := max(max(2 * len(b.buf), b.n + k), 16)
    unsafe {
        nb := b.alloc.alloc(b.alloc.data, cap, 1) else return
        if b.n > 0 { raw.copy(nb.addr, raw.slice_block(b.buf).addr, b.n) }
        if len(b.buf) > 0 { b.alloc.free(b.alloc.data, raw.slice_block(b.buf)) }
        b.buf = raw.make_slice(u8, nb, cap)
    }
    return ok
}

append_raw :: fn(b: *Builder, src: rawptr, k: int) -> Error {
    settle(b)
    return append_bytes(b, src, k)
}

append_bytes :: fn(b: *Builder, src: rawptr, k: int) -> Error {
    reserve(b, k) else return
    unsafe { raw.copy(raw.offset(raw.slice_block(b.buf).addr, b.n), src, k) }
    b.n += k
    return ok
}

// Appends s to b.
//
// Errors: `OutOfMemory` (b is unchanged).
pub append :: fn(b: *Builder, s: string) -> Error {
    if len(s) == 0 { return ok }
    src := raw.Block.{}
    unsafe { src = raw.string_block(s) }
    return append_raw(b, src.addr, len(s))
}

// Appends the UTF-8 encoding of r to b.
//
// Errors: `OutOfMemory` (b is unchanged).
pub append_rune :: fn(b: *Builder, r: rune) -> Error {
    tmp: [4]u8
    n := encode_rune(tmp[..], r)
    src := raw.Block.{}
    unsafe { src = raw.slice_block(tmp[..]) }
    return append_raw(b, src.addr, n)
}

// Appends x in decimal to b.
//
// Errors: `OutOfMemory` (b is unchanged).
pub append_int :: fn(b: *Builder, x: i64) -> Error {
    tmp: [20]u8
    n := format_int(&tmp, x)
    src := raw.Block.{}
    unsafe { src = raw.slice_block(tmp[20 - n..]) }
    return append_raw(b, src.addr, n)
}

// Writes the UTF-8 encoding of r (1 to 4 bytes) to the start of dst and
// returns its length.
pub encode_rune :: fn(dst: []u8, r: rune) -> int
    requires len(dst) >= 4
{
    out := dst
    c := cast(u32, r)
    if c < 0x80 {
        out[0] = truncate(u8, c)
        return 1
    }
    if c < 0x800 {
        out[0] = truncate(u8, 0xC0 | (c >> 6))
        out[1] = truncate(u8, 0x80 | (c & 0x3F))
        return 2
    }
    if c < 0x10000 {
        out[0] = truncate(u8, 0xE0 | (c >> 12))
        out[1] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
        out[2] = truncate(u8, 0x80 | (c & 0x3F))
        return 3
    }
    out[0] = truncate(u8, 0xF0 | (c >> 18))
    out[1] = truncate(u8, 0x80 | ((c >> 12) & 0x3F))
    out[2] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
    out[3] = truncate(u8, 0x80 | (c & 0x3F))
    return 4
}

// Decimal digits of x right-aligned in out; returns the count.
format_int :: fn(out: *[20]u8, x: i64) -> int {
    neg := x < 0
    // work with the negative value so that MIN does not overflow
    v := x
    if !neg { v = -x }
    i := 20
    while true {
        i -= 1
        out[i] = truncate(u8, cast(i64, '0') - v % 10)
        v /= 10
        if v == 0 { break }
    }
    if neg {
        i -= 1
        out[i] = '-'
    }
    return 20 - i
}

// Returns the built string and leaves b empty.
//
// The string owns b's memory: free it with `free`. A `builder_release`
// afterwards does nothing, so `defer str.builder_release(&b)` right after
// `builder` frees b on every early return and is harmless after `finish`.
pub finish :: fn(b: *Builder) -> string {
    settle(b)
    if b.n == 0 {
        builder_release(b)
        return ""
    }
    s := ""
    unsafe { s = raw.make_string(raw.slice_block(b.buf), b.n) }
    b.buf = b.buf[..0]
    b.n = 0
    return s
}

// Returns a Writer that appends to b, and both members fail with
// `OutOfMemory` as `append` does (b is unchanged).
//
// `write` takes bytes, which may split a UTF-8 sequence: it fails with
// `InvalidUtf8` (and appends none of them) unless the bytes written so far
// are UTF-8 or end in a sequence that is valid as far as it goes. The next
// `write` may complete that sequence; anything else (another append,
// `write_str`, `finish`) ends it, and then it is U+FFFD. `builder_len`
// counts its bytes.
//
// b must outlive the Writer.
pub builder_writer :: fn(b: *Builder) -> Writer {
    return Writer.{ data = to_any(b), write = builder_write, write_str = builder_write_str }
}

builder_write :: fn(data: any, b: []u8) -> Error {
    bd := from_any(Builder, data)
    if len(b) == 0 { return ok }
    n0 := bd.n
    src := raw.Block.{}
    unsafe { src = raw.slice_block(b) }
    append_bytes(bd, src.addr, len(b)) else return
    start := n0 - bd.pend
    bad, cut := utf8_scan(bd.buf[start..bd.n])
    pend := 0
    if bad >= 0 {
        if !cut {
            bd.n = n0
            return InvalidUtf8
        }
        pend = bd.n - start - bad
        e := reserve(bd, 3 - pend)          // room for the U+FFFD of settle
        if e != ok {
            bd.n = n0
            return e
        }
    }
    bd.pend = pend
    return ok
}

// Ends the sequence a `write` left incomplete: it becomes U+FFFD, in the
// room that write reserved.
settle :: fn(b: *Builder) {
    if b.pend == 0 { return }
    b.n -= b.pend
    b.pend = 0
    b.buf[b.n] = 0xEF
    b.buf[b.n + 1] = 0xBF
    b.buf[b.n + 2] = 0xBD
    b.n += 3
}

builder_write_str :: fn(data: any, s: string) -> Error {
    return append(from_any(Builder, data), s)
}

// Returns the number of bytes appended to b so far.
//
// Pure.
pub builder_len :: fn(b: *Builder) -> int { return b.n }

// Empties b and keeps its memory for reuse.
pub builder_reset :: fn(b: *Builder) {
    b.n = 0
    b.pend = 0
}

// Frees b's memory and leaves b empty; b may be used again.
pub builder_release :: fn(b: *Builder) {
    if len(b.buf) > 0 {
        unsafe { b.alloc.free(b.alloc.data, raw.slice_block(b.buf)) }
    }
    b.buf = b.buf[..0]
    b.n = 0
    b.pend = 0
}
