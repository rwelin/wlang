# std/encoding/base64

Base64 text of bytes (RFC 4648 §4, §5). An
`Encoding` names the alphabet and whether "=" pads the text to a
multiple of 4: `STD` and `URL` (the URL- and file-name-safe alphabet)
pad, `RAW_STD` and `RAW_URL` do not. Decoding is strict: it accepts
exactly the text that encoding produces (no white space, no missing or
extra padding, no nonzero bits after the last byte). Each direction has
an allocating form and an `_into` form that fills a caller's buffer;
the inputs may be any bytes-like value (`[]u8`, `string` or `bytes`).

Errors: `InvalidData` at the first byte that does not belong and
`UnexpectedEof` when the text ends early, with a `Detail`;
`OutOfMemory`.

```w
s, err := base64.encode(sys.alloc, base64.STD, "hello")
assert(err == ok && s == "aGVsbG8=")
str.free(sys.alloc, s)
b, e2 := base64.decode(sys.alloc, base64.STD, "aGVsbG8=")
assert(e2 == ok && len(b) == 5 && b[4] == 'o')
mem.free_slice(sys.alloc, b)
```

Declarations: [`InvalidData`](#invaliddata) · [`UnexpectedEof`](#unexpectedeof) · [`Writer`](#writer) · [`Encoding`](#encoding) · [`STD`](#std) · [`URL`](#url) · [`RAW_STD`](#raw_std) · [`RAW_URL`](#raw_url) · [`Detail`](#detail) · [`show`](#show) · [`encoded_len`](#encoded_len) · [`decoded_len`](#decoded_len) · [`encode_into`](#encode_into) · [`encode`](#encode) · [`decode_into`](#decode_into) · [`decode`](#decode)

## `InvalidData`

```w
pub InvalidData :: core.InvalidData
```

A byte of the input does not belong there.

## `UnexpectedEof`

```w
pub UnexpectedEof :: core.UnexpectedEof
```

The input ends inside a group.

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `Encoding`

```w
pub Encoding :: struct { … }
```

A base64 variant.

## `STD`

```w
pub STD :: Encoding.{ alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", pad = true }
```

The standard alphabet (A-Z a-z 0-9 + /), padded (RFC 4648 §4).

## `URL`

```w
pub URL :: Encoding.{ alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_", pad = true }
```

The URL- and file-name-safe alphabet (- and _ for + and /), padded
(RFC 4648 §5).

## `RAW_STD`

```w
pub RAW_STD :: Encoding.{ alphabet = STD.alphabet }
```

The standard alphabet without padding.

## `RAW_URL`

```w
pub RAW_URL :: Encoding.{ alphabet = URL.alphabet }
```

The URL-safe alphabet without padding.

## `Detail`

```w
pub Detail :: struct {
    pub offset: int     // the offset of the wrong byte; the length if the text ends early
}
```

Where the input is wrong: the detail of `decode`.

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "base64: byte OFFSET: MSG" (no
newline).

Errors: the writer's.

## `encoded_len`

```w
pub encoded_len :: fn(enc: Encoding, n: int) -> int  requires n >= 0
```

Returns the length of the encoding of n bytes.

Pure.

## `decoded_len`

```w
pub decoded_len :: fn(enc: Encoding, n: int) -> int  requires n >= 0
```

Returns the most bytes that a text of length n decodes to.

Pure.

## `encode_into`

```w
pub encode_into :: fn(dst: []u8, enc: Encoding, src: $B) -> int
    requires bin.is_bytes(B) && len(dst) >= encoded_len(enc, len(src))
```

Writes the base64 text of src to the start of dst and returns its
length.

Example:

```w
buf: [8]u8
n := base64.encode_into(buf[..], base64.RAW_URL, "\x7f\x7f")
assert(n == base64.encoded_len(base64.RAW_URL, 2) && n == 3 && buf[0] == 'f')
```

## `encode`

```w
pub encode :: fn(a: *Allocator, enc: Encoding, src: $B) -> (string, Error)
    requires bin.is_bytes(B)
```

Returns the base64 text of src, in a new allocation from a.

Free it with `str.free`. Errors: `OutOfMemory`.

## `decode_into`

```w
pub decode_into :: fn(dst: []u8, enc: Encoding, src: $B) -> (int, Error(Detail))
    requires bin.is_bytes(B) && len(dst) >= decoded_len(enc, len(src))
```

Decodes the base64 text src into the start of dst and returns the
number of bytes.

Errors: `InvalidData` at the first byte that does not belong (a
non-digit, misplaced or missing "=", nonzero unused bits),
`UnexpectedEof` (at len(src)) if the text ends inside a group; dst is
then partly written.

## `decode`

```w
pub decode :: fn(a: *Allocator, enc: Encoding, src: $B) -> ([]u8, Error(Detail))
    requires bin.is_bytes(B)
```

Returns the bytes of the base64 text src, in a new allocation from a.

Free them with `mem.free_slice`. Errors: as `decode_into` (nothing is
allocated then); `OutOfMemory`.

