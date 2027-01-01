// std/bin: binary data. Comparison and search of byte sequences, fixed-
// width integers in little- and big-endian order, and LEB128 variable-
// length integers. The functions that read take any bytes-like value:
// `[]u8`, `string` or `bytes` (`is_bytes`); the ones that write take a
// `[]u8`.
//
// Errors: `UnexpectedEof` when a varint is cut off and `InvalidData` when
// it is too long, with a `Detail`.
core :: import "std/core"

// Input ended inside a value.
pub UnexpectedEof :: core.UnexpectedEof
// A value is malformed.
pub InvalidData :: core.InvalidData
// A sink of bytes (`core.Writer`), for `show`.
pub Writer :: core.Writer

// Reports whether B is a bytes-like type: `[]u8`, `string` or `bytes`, the
// constraint of the functions that read.
pub is_bytes :: fn($B: type) -> bool {
    return B == []u8 || B == string || B == bytes
}

// Reports whether x and y hold the same bytes, for two different
// bytes-like types (two strings compare with `==`).
//
// Cost: instantiates one function per pair of types. Pure.
pub equal :: fn(x: $A, y: $B) -> bool
    requires is_bytes(A) && is_bytes(B)
{
    if len(x) != len(y) { return false }
    for i in 0..len(x) {
        if x[i] != y[i] { return false }
    }
    return true
}

// Returns the offset of the first occurrence of sub in b at or after
// offset from, or none.
//
// Cost: O(len(b) * len(sub)); instantiates one function per pair of
// types. Pure.
pub index :: fn(b: $A, sub: $B, from: int) -> ?int
    requires is_bytes(A) && is_bytes(B)
    requires from >= 0 && from <= len(b)
{
    i := from
    while i + len(sub) <= len(b) {
        j := 0
        while j < len(sub) && b[i + j] == sub[j] { j += 1 }
        if j == len(sub) { return i }
        i += 1
    }
    return none
}

// Returns the u16 stored little-endian at b[i..i+2].
//
// Pure.
pub le_u16 :: fn(b: $B, i: int) -> u16
    requires is_bytes(B) && i >= 0 && i + 2 <= len(b)
{
    return cast(u16, b[i]) | cast(u16, b[i + 1]) << 8
}

// Returns the u32 stored little-endian at b[i..i+4].
//
// Pure.
pub le_u32 :: fn(b: $B, i: int) -> u32
    requires is_bytes(B) && i >= 0 && i + 4 <= len(b)
{
    return cast(u32, b[i]) | cast(u32, b[i + 1]) << 8 | cast(u32, b[i + 2]) << 16 | cast(u32, b[i + 3]) << 24
}

// Returns the u64 stored little-endian at b[i..i+8].
//
// Pure.
pub le_u64 :: fn(b: $B, i: int) -> u64
    requires is_bytes(B) && i >= 0 && i + 8 <= len(b)
{
    return cast(u64, le_u32(b, i)) | cast(u64, le_u32(b, i + 4)) << 32
}

// Returns the u16 stored big-endian at b[i..i+2].
//
// Pure.
pub be_u16 :: fn(b: $B, i: int) -> u16
    requires is_bytes(B) && i >= 0 && i + 2 <= len(b)
{
    return cast(u16, b[i]) << 8 | cast(u16, b[i + 1])
}

// Returns the u32 stored big-endian at b[i..i+4].
//
// Pure.
pub be_u32 :: fn(b: $B, i: int) -> u32
    requires is_bytes(B) && i >= 0 && i + 4 <= len(b)
{
    return cast(u32, b[i]) << 24 | cast(u32, b[i + 1]) << 16 | cast(u32, b[i + 2]) << 8 | cast(u32, b[i + 3])
}

// Returns the u64 stored big-endian at b[i..i+8].
//
// Pure.
pub be_u64 :: fn(b: $B, i: int) -> u64
    requires is_bytes(B) && i >= 0 && i + 8 <= len(b)
{
    return cast(u64, be_u32(b, i)) << 32 | cast(u64, be_u32(b, i + 4))
}

// Stores x little-endian at b[i..i+2].
pub put_le_u16 :: fn(b: []u8, i: int, x: u16)
    requires i >= 0 && i + 2 <= len(b)
{
    b[i] = truncate(u8, x)
    b[i + 1] = truncate(u8, x >> 8)
}

// Stores x little-endian at b[i..i+4].
pub put_le_u32 :: fn(b: []u8, i: int, x: u32)
    requires i >= 0 && i + 4 <= len(b)
{
    for k in 0..4 { b[i + k] = truncate(u8, x >> (8 * k)) }
}

// Stores x little-endian at b[i..i+8].
pub put_le_u64 :: fn(b: []u8, i: int, x: u64)
    requires i >= 0 && i + 8 <= len(b)
{
    for k in 0..8 { b[i + k] = truncate(u8, x >> (8 * k)) }
}

// Stores x big-endian at b[i..i+2].
pub put_be_u16 :: fn(b: []u8, i: int, x: u16)
    requires i >= 0 && i + 2 <= len(b)
{
    b[i] = truncate(u8, x >> 8)
    b[i + 1] = truncate(u8, x)
}

// Stores x big-endian at b[i..i+4].
pub put_be_u32 :: fn(b: []u8, i: int, x: u32)
    requires i >= 0 && i + 4 <= len(b)
{
    for k in 0..4 { b[i + k] = truncate(u8, x >> (24 - 8 * k)) }
}

// Stores x big-endian at b[i..i+8].
pub put_be_u64 :: fn(b: []u8, i: int, x: u64)
    requires i >= 0 && i + 8 <= len(b)
{
    for k in 0..8 { b[i + k] = truncate(u8, x >> (56 - 8 * k)) }
}

// Where a varint is wrong: the detail of `uvarint` and `varint`.
#tag core.shown_by(Detail, show)
pub Detail :: struct {
    pub offset: int     // the offset of the varint's first byte
}

// Writes err and its detail to w as "varint at OFFSET: MSG" (no
// newline).
//
// Errors: the writer's.
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error {
    buf: [20]u8
    i := 20
    v := d.offset
    while true {
        i -= 1
        buf[i] = truncate(u8, cast(int, '0') + v % 10)
        v /= 10
        if v <= 0 { break }
    }
    e := w.write_str(w.data, "varint at ")
    if e == ok { e = w.write(w.data, buf[i..]) }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

// Returns the unsigned LEB128 value at b[i..] and its length in bytes (1
// to 10).
//
// Errors: `UnexpectedEof` if b ends inside it; `InvalidData` if it is
// longer than 10 bytes or does not fit a u64. Pure.
pub uvarint :: fn(b: $B, i: int) -> (u64, int, Error(Detail))
    requires is_bytes(B) && i >= 0 && i <= len(b)
{
    x: u64 = 0
    for k in 0..10 {
        if i + k >= len(b) { return _, _, UnexpectedEof, Detail.{ offset = i } }
        c := b[i + k]
        if k == 9 && c > 1 { return _, _, InvalidData, Detail.{ offset = i } }
        x |= cast(u64, c & 0x7F) << (7 * k)
        if c < 0x80 { return x, k + 1, ok }
    }
    return _, _, InvalidData, Detail.{ offset = i }
}

// Returns the signed (zigzag) LEB128 value at b[i..] and its length in
// bytes: 0, -1, 1, -2, … are stored as the uvarints 0, 1, 2, 3, ….
//
// Errors: as `uvarint`. Pure.
pub varint :: fn(b: $B, i: int) -> (i64, int, Error(Detail))
    requires is_bytes(B) && i >= 0 && i <= len(b)
{
    u, n := uvarint(b, i) else return
    v := cast(i64, u >> 1)
    if u & 1 == 1 { v = -v - 1 }
    return v, n, ok
}

// The most bytes a varint takes.
pub MAX_VARINT :: 10

// Stores x as an unsigned LEB128 value at b[i..] and returns its length.
pub put_uvarint :: fn(b: []u8, i: int, x: u64) -> int
    requires i >= 0 && i + MAX_VARINT <= len(b)
{
    v := x
    k := 0
    while v >= 0x80 {
        b[i + k] = truncate(u8, v) | 0x80
        v >>= 7
        k += 1
    }
    b[i + k] = truncate(u8, v)
    return k + 1
}

// Stores x as a signed (zigzag) LEB128 value at b[i..] and returns its
// length.
pub put_varint :: fn(b: []u8, i: int, x: i64) -> int
    requires i >= 0 && i + MAX_VARINT <= len(b)
{
    u: u64 = 0
    if x >= 0 { u = cast(u64, x) << 1 } else { u = cast(u64, -(x + 1)) << 1 | 1 }
    return put_uvarint(b, i, u)
}
