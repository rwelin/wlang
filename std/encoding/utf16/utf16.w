// std/encoding/utf16: UTF-16 (RFC 2781). It is the encoding of text in
// 16-bit code units that Windows, Java and JavaScript strings use: code points
// below U+10000 are one unit, the others a surrogate pair. Strings convert
// to units and back; decoding rejects unpaired surrogates.
//
// Errors: `InvalidData` at an unpaired surrogate, with a `Detail`;
// `OutOfMemory`.
core :: import "std/core"
str  :: import "std/str"
mem  :: import "std/mem"

// A unit is a surrogate without its partner.
pub InvalidData :: core.InvalidData
// A sink of bytes (`core.Writer`), for `show`.
pub Writer :: core.Writer

// Where the input is wrong: the detail of `decode`.
#tag core.shown_by(Detail, show)
pub Detail :: struct {
    pub index: int      // the index of the unpaired surrogate
}

// Writes err and its detail to w as "utf16: unit INDEX: MSG" (no
// newline).
//
// Errors: the writer's.
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error {
    buf: [20]u8
    i := 20
    v := d.index
    while true {
        i -= 1
        buf[i] = truncate(u8, cast(int, '0') + v % 10)
        v /= 10
        if v <= 0 { break }
    }
    e := w.write_str(w.data, "utf16: unit ")
    if e == ok { e = w.write(w.data, buf[i..]) }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

// Returns the number of UTF-16 units that encode s.
//
// Pure.
pub encoded_len :: fn(s: string) -> int {
    n := 0
    for i in 0..len(s) {
        c := s[i]
        if c & 0xC0 != 0x80 { n += 1 }      // a code point starts
        if c >= 0xF0 { n += 1 }             // and needs a pair
    }
    return n
}

// Writes the UTF-16 units of s to the start of dst and returns their
// number.
pub encode_into :: fn(dst: []u16, s: string) -> int
    requires len(dst) >= encoded_len(s)
{
    o := 0
    i := 0
    while i < len(s) {
        r, size := str.decode(s, i)
        c := cast(u32, r)
        if c >= 0x10000 {
            c -= 0x10000
            dst[o] = truncate(u16, 0xD800 + (c >> 10))
            dst[o + 1] = truncate(u16, 0xDC00 + (c & 0x3FF))
            o += 2
        } else {
            dst[o] = truncate(u16, c)
            o += 1
        }
        i += size
    }
    return o
}

// Returns the UTF-16 units of s, in a new allocation from a.
//
// Free them with `mem.free_slice`. Errors: `OutOfMemory`.
pub encode :: fn(a: *Allocator, s: string) -> ([]u16, Error) {
    units: []u16
    units = mem.make(a, encoded_len(s)) else return
    _ = encode_into(units, s)
    return units, ok
}

// Returns the text of the UTF-16 units src, in a new allocation from a.
//
// Free it with `str.free`. Errors: `InvalidData` at the first surrogate
// without its partner (nothing is allocated then); `OutOfMemory`.
pub decode :: fn(a: *Allocator, src: []u16) -> (string, Error(Detail)) {
    b := str.builder(a)
    i := 0
    while i < len(src) {
        c := cast(u32, src[i])
        if c >= 0xD800 && c < 0xE000 {
            if c >= 0xDC00 || i + 1 == len(src) || src[i + 1] < 0xDC00 || src[i + 1] >= 0xE000 {
                str.builder_release(&b)
                return _, InvalidData, Detail.{ index = i }
            }
            c = 0x10000 + ((c - 0xD800) << 10) + (cast(u32, src[i + 1]) - 0xDC00)
            i += 1
        }
        err := str.append_rune(&b, cast(rune, c))
        if err != ok {
            str.builder_release(&b)
            return _, err
        }
        i += 1
    }
    return str.finish(&b), ok
}
