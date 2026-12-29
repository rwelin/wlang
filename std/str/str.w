// std/str (spec §18.4). Strings are immutable, valid UTF-8 byte sequences.
raw :: import "std/raw"
core :: import "std/core"

pub InvalidUtf8 :: core.InvalidUtf8

// The detail of InvalidUtf8 (spec std.str.utf8_detail).
pub Utf8Detail :: struct {
    pub offset: int     // byte offset of the first byte of the first invalid sequence
}

// The offset of the first sequence of b that is not valid UTF-8 (overlong
// forms, surrogates, values > U+10FFFF, truncated), or -1.
utf8_error :: fn(b: []u8) -> int {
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
            return i
        }
        if i + need >= n { return i }
        for k in 1..need + 1 {
            d := b[i + k]
            if k == 1 {
                if d < lo || d > hi { return i }
            } else if d < 0x80 || d > 0xBF {
                return i
            }
        }
        i += need + 1
    }
    return -1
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

pub from_bytes :: fn(a: *Allocator, b: []u8) -> (string, Error(Utf8Detail)) {
    bad := utf8_error(b)
    if bad >= 0 { return _, InvalidUtf8, Utf8Detail.{ offset = bad } }
    if len(b) == 0 { return "", ok }
    src := raw.Block.{}
    unsafe { src = raw.slice_block(b) }
    blk, err := copy_out(a, src.addr, len(b))
    if err != ok { return _, err }
    s := ""
    unsafe { s = raw.make_string(blk, len(b)) }
    return s, ok
}

pub view_bytes :: unsafe fn(b: []u8) -> (string, Error(Utf8Detail)) {
    bad := utf8_error(b)
    if bad >= 0 { return _, InvalidUtf8, Utf8Detail.{ offset = bad } }
    if len(b) == 0 { return "", ok }
    return raw.make_string(raw.slice_block(b), len(b)), ok
}

pub to_bytes :: fn(a: *Allocator, s: string) -> ([]u8, Error) {
    if len(s) == 0 {
        e: []u8
        return e, ok
    }
    src := raw.Block.{}
    unsafe { src = raw.string_block(s) }
    blk, err := copy_out(a, src.addr, len(s))
    if err != ok { return _, err }
    r: []u8
    unsafe { r = raw.make_slice(u8, blk, len(s)) }
    return r, ok
}

pub clone :: fn(a: *Allocator, s: string) -> (string, Error) {
    if len(s) == 0 { return "", ok }
    src := raw.Block.{}
    unsafe { src = raw.string_block(s) }
    blk, err := copy_out(a, src.addr, len(s))
    if err != ok { return _, err }
    r := ""
    unsafe { r = raw.make_string(blk, len(s)) }
    return r, ok
}

// s must start its allocation (as returned by clone, from_bytes, finish).
pub free :: fn(a: *Allocator, s: string) {
    if len(s) == 0 { return }
    _ = s[0]                    // traps (stale) if s was already freed
    unsafe { a.free(a.data, raw.string_block(s)) }
}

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

pub find :: fn(s: string, sub: string) -> ?int {
    i := 0
    while i + len(sub) <= len(s) {
        j := 0
        while j < len(sub) && s[i + j] == sub[j] {
            j += 1
        }
        if j == len(sub) { return i }
        i += 1
    }
    return none
}

pub starts_with :: fn(s: string, prefix: string) -> bool {
    if len(prefix) > len(s) { return false }
    for i in 0..len(prefix) {
        if s[i] != prefix[i] { return false }
    }
    return true
}

// The code point starting at byte i (U+FFFD with size 1 inside a code point).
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

pub Builder :: struct {
    alloc: *Allocator
    buf:   []u8         // the whole allocation (capacity = len(buf))
    n:     int          // bytes used
}

pub builder :: fn(a: *Allocator) -> Builder { return Builder.{ alloc = a } }

// Makes room for k more bytes.
reserve :: fn(b: *Builder, k: int) -> Error {
    if b.n + k <= len(b.buf) { return ok }
    cap := max(max(2 * len(b.buf), b.n + k), 16)
    nb := raw.Block.{}
    err := ok
    unsafe {
        nb, err = b.alloc.alloc(b.alloc.data, cap, 1)
        if err != ok { return err }
        if b.n > 0 { raw.copy(nb.addr, raw.slice_block(b.buf).addr, b.n) }
        if len(b.buf) > 0 { b.alloc.free(b.alloc.data, raw.slice_block(b.buf)) }
        b.buf = raw.make_slice(u8, nb, cap)
    }
    return ok
}

append_raw :: fn(b: *Builder, src: rawptr, k: int) -> Error {
    err := reserve(b, k)
    if err != ok { return err }
    unsafe { raw.copy(raw.offset(raw.slice_block(b.buf).addr, b.n), src, k) }
    b.n += k
    return ok
}

pub append :: fn(b: *Builder, s: string) -> Error {
    if len(s) == 0 { return ok }
    src := raw.Block.{}
    unsafe { src = raw.string_block(s) }
    return append_raw(b, src.addr, len(s))
}

pub append_rune :: fn(b: *Builder, r: rune) -> Error {
    tmp: [4]u8
    n := encode_rune(&tmp, r)
    src := raw.Block.{}
    unsafe { src = raw.slice_block(tmp[..]) }
    return append_raw(b, src.addr, n)
}

pub append_int :: fn(b: *Builder, x: i64) -> Error {
    tmp: [20]u8
    n := format_int(&tmp, x)
    src := raw.Block.{}
    unsafe { src = raw.slice_block(tmp[20 - n..]) }
    return append_raw(b, src.addr, n)
}

// UTF-8 bytes of r into out; returns the count.
encode_rune :: fn(out: *[4]u8, r: rune) -> int {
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

// Transfers the buffer; b becomes empty. Free the result with str.free.
pub finish :: fn(b: *Builder) -> string {
    if b.n == 0 {
        builder_free(b)
        return ""
    }
    s := ""
    unsafe { s = raw.make_string(raw.slice_block(b.buf), b.n) }
    b.buf = b.buf[..0]
    b.n = 0
    return s
}

pub builder_free :: fn(b: *Builder) {
    if len(b.buf) > 0 {
        unsafe { b.alloc.free(b.alloc.data, raw.slice_block(b.buf)) }
    }
    b.buf = b.buf[..0]
    b.n = 0
}
