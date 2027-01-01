// std/encoding/hex: hexadecimal text of bytes (RFC 4648 §8, base16). Two
// digits stand for a byte, lowercase when encoding, either case when decoding.
// Each direction has an allocating form and an `_into` form that fills a
// caller's buffer; the inputs may be any bytes-like value (`[]u8`,
// `string` or `bytes`).
//
// Errors: `InvalidData` at a byte that is not a hex digit and
// `UnexpectedEof` for an odd length, with a `Detail`; `OutOfMemory`.
core :: import "std/core"
bin  :: import "std/bin"
raw  :: import "std/raw"
mem  :: import "std/mem"

// A byte of the input is not a hexadecimal digit.
pub InvalidData :: core.InvalidData
// The input ends inside a byte (its length is odd).
pub UnexpectedEof :: core.UnexpectedEof
// A sink of bytes (`core.Writer`), for `show`.
pub Writer :: core.Writer

// Where the input is wrong: the detail of `decode`.
pub Detail :: struct {
    pub offset: int     // the offset of the wrong byte; the length for an odd length
}

// Writes err and its detail to w as "hex: byte OFFSET: MSG" (no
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
    e := w.write_str(w.data, "hex: byte ")
    if e == ok { e = w.write(w.data, buf[i..]) }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

DIGITS :: "0123456789abcdef"

// Returns the length of the encoding of n bytes.
//
// Pure.
pub encoded_len :: fn(n: int) -> int  requires n >= 0 { return 2 * n }

// Returns the most bytes that the encoding of length n decodes to.
//
// Pure.
pub decoded_len :: fn(n: int) -> int  requires n >= 0 { return n / 2 }

// Writes the hexadecimal digits of src to the start of dst and returns
// their number.
pub encode_into :: fn(dst: []u8, src: $B) -> int
    requires bin.is_bytes(B) && len(dst) >= encoded_len(len(src))
{
    for i in 0..len(src) {
        c := src[i]
        dst[2 * i] = DIGITS[cast(int, c >> 4)]
        dst[2 * i + 1] = DIGITS[cast(int, c & 15)]
    }
    return 2 * len(src)
}

// Returns the hexadecimal text of src, in a new allocation from a.
//
// Free it with `str.free`. Errors: `OutOfMemory`.
pub encode :: fn(a: *Allocator, src: $B) -> (string, Error)
    requires bin.is_bytes(B)
{
    n := encoded_len(len(src))
    if n == 0 { return "", ok }
    blk := raw.Block.{}
    err := ok
    unsafe { blk, err = a.alloc(a.data, n, 1) }
    if err != ok { return _, err }
    dst: []u8
    unsafe { dst = raw.make_slice(u8, blk, n) }
    _ = encode_into(dst, src)
    s := ""
    unsafe { s = raw.make_string(blk, n) }      // ASCII digits
    return s, ok
}

value :: fn(c: u8) -> int {
    if c >= '0' && c <= '9' { return cast(int, c - '0') }
    if c >= 'a' && c <= 'f' { return cast(int, c - 'a') + 10 }
    if c >= 'A' && c <= 'F' { return cast(int, c - 'A') + 10 }
    return -1
}

// Decodes the hexadecimal text src into the start of dst and returns the
// number of bytes.
//
// Errors: `InvalidData` at the first byte that is not a digit,
// `UnexpectedEof` (at len(src)) if the length is odd; dst is then partly
// written.
pub decode_into :: fn(dst: []u8, src: $B) -> (int, Error(Detail))
    requires bin.is_bytes(B) && len(dst) >= decoded_len(len(src))
{
    n := len(src) / 2
    for i in 0..n {
        hi := value(src[2 * i])
        if hi < 0 { return _, InvalidData, Detail.{ offset = 2 * i } }
        lo := value(src[2 * i + 1])
        if lo < 0 { return _, InvalidData, Detail.{ offset = 2 * i + 1 } }
        dst[i] = truncate(u8, cast(u64, hi * 16 + lo))
    }
    if len(src) % 2 == 1 {
        if value(src[len(src) - 1]) < 0 { return _, InvalidData, Detail.{ offset = len(src) - 1 } }
        return _, UnexpectedEof, Detail.{ offset = len(src) }
    }
    return n, ok
}

// Returns the bytes of the hexadecimal text src, in a new allocation from
// a.
//
// Free them with `mem.free_slice`. Errors: as `decode_into` (nothing is
// allocated then); `OutOfMemory`.
pub decode :: fn(a: *Allocator, src: $B) -> ([]u8, Error(Detail))
    requires bin.is_bytes(B)
{
    n := decoded_len(len(src))
    if n == 0 {
        k, err, d := decode_into([]u8.{}, src)
        if err != ok { return _, err, d }
        return []u8.{}, ok
    }
    dst: []u8
    dst, err := mem.make(a, n)
    if err != ok { return _, err }
    k, e2, d := decode_into(dst, src)
    if e2 != ok {
        mem.free_slice(a, dst)
        return _, e2, d
    }
    return dst[..k], ok
}
