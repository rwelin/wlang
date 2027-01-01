// std/encoding/base64: base64 text of bytes (RFC 4648 §4, §5). An
// `Encoding` names the alphabet and whether "=" pads the text to a
// multiple of 4: `STD` and `URL` (the URL- and file-name-safe alphabet)
// pad, `RAW_STD` and `RAW_URL` do not. Decoding is strict: it accepts
// exactly the text that encoding produces (no white space, no missing or
// extra padding, no nonzero bits after the last byte). Each direction has
// an allocating form and an `_into` form that fills a caller's buffer;
// the inputs may be any bytes-like value (`[]u8`, `string` or `bytes`).
//
// Errors: `InvalidData` at the first byte that does not belong and
// `UnexpectedEof` when the text ends early, with a `Detail`;
// `OutOfMemory`.
core :: import "std/core"
bin  :: import "std/bin"
raw  :: import "std/raw"
mem  :: import "std/mem"

// A byte of the input does not belong there.
pub InvalidData :: core.InvalidData
// The input ends inside a group.
pub UnexpectedEof :: core.UnexpectedEof
// A sink of bytes (`core.Writer`), for `show`.
pub Writer :: core.Writer

// A base64 variant.
pub Encoding :: struct {
    alphabet: string    // the 64 digits
    pad:      bool      // the text is padded with "=" to a multiple of 4
}

// The standard alphabet (A-Z a-z 0-9 + /), padded (RFC 4648 §4).
pub STD :: Encoding.{ alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", pad = true }
// The URL- and file-name-safe alphabet (- and _ for + and /), padded
// (RFC 4648 §5).
pub URL :: Encoding.{ alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_", pad = true }
// The standard alphabet without padding.
pub RAW_STD :: Encoding.{ alphabet = STD.alphabet }
// The URL-safe alphabet without padding.
pub RAW_URL :: Encoding.{ alphabet = URL.alphabet }

// Where the input is wrong: the detail of `decode`.
pub Detail :: struct {
    pub offset: int     // the offset of the wrong byte; the length if the text ends early
}

// Writes err and its detail to w as "base64: byte OFFSET: MSG" (no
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
    e := w.write_str(w.data, "base64: byte ")
    if e == ok { e = w.write(w.data, buf[i..]) }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

// Returns the length of the encoding of n bytes.
//
// Pure.
pub encoded_len :: fn(enc: Encoding, n: int) -> int  requires n >= 0 {
    if enc.pad { return (n + 2) / 3 * 4 }
    return n / 3 * 4 + (n % 3 * 4 + 2) / 3
}

// Returns the most bytes that a text of length n decodes to.
//
// Pure.
pub decoded_len :: fn(enc: Encoding, n: int) -> int  requires n >= 0 {
    return n / 4 * 3 + n % 4 * 3 / 4
}

// Writes the base64 text of src to the start of dst and returns its
// length.
pub encode_into :: fn(dst: []u8, enc: Encoding, src: $B) -> int
    requires bin.is_bytes(B) && len(dst) >= encoded_len(enc, len(src))
{
    al := enc.alphabet
    n := len(src)
    o := 0
    i := 0
    while i + 3 <= n {
        v := cast(u32, src[i]) << 16 | cast(u32, src[i + 1]) << 8 | cast(u32, src[i + 2])
        for k in 0..4 { dst[o + k] = al[cast(int, (v >> (18 - 6 * k)) & 63)] }
        i += 3
        o += 4
    }
    rest := n - i
    if rest > 0 {
        v := cast(u32, src[i]) << 16
        if rest == 2 { v |= cast(u32, src[i + 1]) << 8 }
        for k in 0..rest + 1 { dst[o + k] = al[cast(int, (v >> (18 - 6 * k)) & 63)] }
        o += rest + 1
        if enc.pad {
            for k in rest + 1..4 {
                dst[o] = '='
                o += 1
            }
        }
    }
    return o
}

// Returns the base64 text of src, in a new allocation from a.
//
// Free it with `str.free`. Errors: `OutOfMemory`.
pub encode :: fn(a: *Allocator, enc: Encoding, src: $B) -> (string, Error)
    requires bin.is_bytes(B)
{
    n := encoded_len(enc, len(src))
    if n == 0 { return "", ok }
    dst: []u8
    dst, err := mem.make(a, n)
    if err != ok { return _, err }
    _ = encode_into(dst, enc, src)
    s := ""
    unsafe { s = raw.make_string(raw.slice_block(dst), n) }      // ASCII only
    return s, ok
}

// The value of the digit c in alphabet al, or -1.
value :: fn(al: string, c: u8) -> int {
    if c >= 'A' && c <= 'Z' { return cast(int, c - 'A') }
    if c >= 'a' && c <= 'z' { return cast(int, c - 'a') + 26 }
    if c >= '0' && c <= '9' { return cast(int, c - '0') + 52 }
    if c == al[62] { return 62 }
    if c == al[63] { return 63 }
    return -1
}

// Decodes the base64 text src into the start of dst and returns the
// number of bytes.
//
// Errors: `InvalidData` at the first byte that does not belong (a
// non-digit, misplaced or missing "=", nonzero unused bits),
// `UnexpectedEof` (at len(src)) if the text ends inside a group; dst is
// then partly written.
pub decode_into :: fn(dst: []u8, enc: Encoding, src: $B) -> (int, Error(Detail))
    requires bin.is_bytes(B) && len(dst) >= decoded_len(enc, len(src))
{
    al := enc.alphabet
    n := len(src)
    o := 0
    i := 0
    while i < n {
        // one group of up to 4 digits
        v: u32 = 0
        k := 0
        while k < 4 && i + k < n && src[i + k] != '=' {
            d := value(al, src[i + k])
            if d < 0 { return _, InvalidData, Detail.{ offset = i + k } }
            v = v << 6 | cast(u32, d)
            k += 1
        }
        if k == 4 {
            dst[o] = truncate(u8, v >> 16)
            dst[o + 1] = truncate(u8, v >> 8)
            dst[o + 2] = truncate(u8, v)
            o += 3
            i += 4
            continue
        }
        // the last group: k digits, then padding (or the end)
        end := i + k
        if k < 2 {
            if end < n { return _, InvalidData, Detail.{ offset = end } }
            if k == 0 { return o, ok }
            return _, UnexpectedEof, Detail.{ offset = n }
        }
        if enc.pad {
            for p in k..4 {
                if end == n { return _, UnexpectedEof, Detail.{ offset = n } }
                if src[end] != '=' { return _, InvalidData, Detail.{ offset = end } }
                end += 1
            }
        }
        if end < n { return _, InvalidData, Detail.{ offset = end } }
        // the unused low bits must be zero
        unused := 6 * k - 8 * (k - 1)
        if v & ((cast(u32, 1) << unused) - 1) != 0 { return _, InvalidData, Detail.{ offset = i + k - 1 } }
        v >>= unused
        for b in 0..k - 1 { dst[o + b] = truncate(u8, v >> (8 * (k - 2 - b))) }
        return o + k - 1, ok
    }
    return o, ok
}

// Returns the bytes of the base64 text src, in a new allocation from a.
//
// Free them with `mem.free_slice`. Errors: as `decode_into` (nothing is
// allocated then); `OutOfMemory`.
pub decode :: fn(a: *Allocator, enc: Encoding, src: $B) -> ([]u8, Error(Detail))
    requires bin.is_bytes(B)
{
    n := decoded_len(enc, len(src))
    if n == 0 {
        k, err, d := decode_into([]u8.{}, enc, src)
        if err != ok { return _, err, d }
        return []u8.{}, ok
    }
    dst: []u8
    dst, err := mem.make(a, n)
    if err != ok { return _, err }
    k, e2, d := decode_into(dst, enc, src)
    if e2 != ok {
        mem.free_slice(a, dst)
        return _, e2, d
    }
    if k == 0 {
        mem.free_slice(a, dst)
        return []u8.{}, ok
    }
    return dst[..k], ok
}
