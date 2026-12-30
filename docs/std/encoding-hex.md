# std/encoding/hex

Hexadecimal text of bytes (RFC 4648 §8, base16). Two
digits stand for a byte, lowercase when encoding, either case when decoding.
Each direction has an allocating form and an `_into` form that fills a
caller's buffer; the inputs may be any bytes-like value (`[]u8`,
`string` or `bytes`).

Errors: `InvalidData` at a byte that is not a hex digit and
`UnexpectedEof` for an odd length, with a `Detail`; `OutOfMemory`.

```w
s, err := hex.encode(sys.alloc, "W!")
assert(err == ok && s == "5721")
str.free(sys.alloc, s)
b, e2 := hex.decode(sys.alloc, "C0ffee")
assert(e2 == ok && len(b) == 3 && b[0] == 0xC0)
mem.free_slice(sys.alloc, b)
```

Declarations: [`InvalidData`](#invaliddata) · [`UnexpectedEof`](#unexpectedeof) · [`Writer`](#writer) · [`Detail`](#detail) · [`show`](#show) · [`encoded_len`](#encoded_len) · [`decoded_len`](#decoded_len) · [`encode_into`](#encode_into) · [`encode`](#encode) · [`decode_into`](#decode_into) · [`decode`](#decode)

## `InvalidData`

```w
pub InvalidData :: core.InvalidData
```

A byte of the input is not a hexadecimal digit.

## `UnexpectedEof`

```w
pub UnexpectedEof :: core.UnexpectedEof
```

The input ends inside a byte (its length is odd).

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `Detail`

```w
pub Detail :: struct {
    pub offset: int     // the offset of the wrong byte; the length for an odd length
}
```

Where the input is wrong: the detail of `decode`.

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "hex: byte OFFSET: MSG" (no
newline).

Errors: the writer's.

## `encoded_len`

```w
pub encoded_len :: fn(n: int) -> int  requires n >= 0
```

Returns the length of the encoding of n bytes.

Pure.

## `decoded_len`

```w
pub decoded_len :: fn(n: int) -> int  requires n >= 0
```

Returns the most bytes that the encoding of length n decodes to.

Pure.

## `encode_into`

```w
pub encode_into :: fn(dst: []u8, src: $B) -> int
    requires bin.is_bytes(B) && len(dst) >= encoded_len(len(src))
```

Writes the hexadecimal digits of src to the start of dst and returns
their number.

## `encode`

```w
pub encode :: fn(a: *Allocator, src: $B) -> (string, Error)
    requires bin.is_bytes(B)
```

Returns the hexadecimal text of src, in a new allocation from a.

Free it with `str.free`. Errors: `OutOfMemory`.

## `decode_into`

```w
pub decode_into :: fn(dst: []u8, src: $B) -> (int, Error(Detail))
    requires bin.is_bytes(B) && len(dst) >= decoded_len(len(src))
```

Decodes the hexadecimal text src into the start of dst and returns the
number of bytes.

Errors: `InvalidData` at the first byte that is not a digit,
`UnexpectedEof` (at len(src)) if the length is odd; dst is then partly
written.

Example:

```w
buf: [4]u8
_, err, d := hex.decode_into(buf[..], "12zz")
assert(err == hex.InvalidData && d.offset == 2)
```

## `decode`

```w
pub decode :: fn(a: *Allocator, src: $B) -> ([]u8, Error(Detail))
    requires bin.is_bytes(B)
```

Returns the bytes of the hexadecimal text src, in a new allocation from
a.

Free them with `mem.free_slice`. Errors: as `decode_into` (nothing is
allocated then); `OutOfMemory`.

