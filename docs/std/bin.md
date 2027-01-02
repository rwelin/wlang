# std/bin

Binary data. Comparison and search of byte sequences, fixed-
width integers in little- and big-endian order, and LEB128 variable-
length integers. The functions that read take any bytes-like value:
`[]u8`, `string` or `bytes` (`is_bytes`); the ones that write take a
`[]u8`.

Errors: `UnexpectedEof` when a varint is cut off and `InvalidData` when
it is too long, with a `Detail`.

```w
buf: [8]u8
bin.put_be_u32(buf[..], 0, 0xCAFE_F00D)
assert(buf[0] == 0xCA && bin.be_u32(buf[..], 0) == 0xCAFE_F00D && bin.le_u16(buf[..], 0) == 0xFECA)
assert(bin.equal("W", cast(bytes, "W")) && unwrap(bin.index(buf[..], buf[3..4], 0)) == 3)
```

Declarations: [`UnexpectedEof`](#unexpectedeof) · [`InvalidData`](#invaliddata) · [`Writer`](#writer) · [`is_bytes`](#is_bytes) · [`equal`](#equal) · [`index`](#index) · [`le_u16`](#le_u16) · [`le_u32`](#le_u32) · [`le_u64`](#le_u64) · [`be_u16`](#be_u16) · [`be_u32`](#be_u32) · [`be_u64`](#be_u64) · [`put_le_u16`](#put_le_u16) · [`put_le_u32`](#put_le_u32) · [`put_le_u64`](#put_le_u64) · [`put_be_u16`](#put_be_u16) · [`put_be_u32`](#put_be_u32) · [`put_be_u64`](#put_be_u64) · [`Detail`](#detail) · [`show`](#show) · [`uvarint`](#uvarint) · [`varint`](#varint) · [`MAX_VARINT`](#max_varint) · [`put_uvarint`](#put_uvarint) · [`put_varint`](#put_varint)

## `UnexpectedEof`

```w
pub UnexpectedEof :: core.UnexpectedEof
```

Input ended inside a value.

## `InvalidData`

```w
pub InvalidData :: core.InvalidData
```

A value is malformed.

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `is_bytes`

```w
pub is_bytes :: fn($B: type) -> bool
```

Reports whether B is a bytes-like type: `[]u8`, `string` or `bytes`, the
constraint of the functions that read.

## `equal`

```w
pub equal :: fn(x: $A, y: $B) -> bool
    requires is_bytes(A) && is_bytes(B)
```

Reports whether x and y hold the same bytes, for two different
bytes-like types (two strings compare with `==`).

Cost: instantiates one function per pair of types. Pure.

## `index`

```w
pub index :: fn(b: $A, sub: $B, from: int) -> ?int
    requires is_bytes(A) && is_bytes(B)
    requires from >= 0 && from <= len(b)
```

Returns the offset of the first occurrence of sub in b at or after
offset from, or none.

Cost: O(len(b) * len(sub)); instantiates one function per pair of
types. Pure.

## `le_u16`

```w
pub le_u16 :: fn(b: $B, i: int) -> u16
    requires is_bytes(B) && i >= 0 && i + 2 <= len(b)
```

Returns the u16 stored little-endian at b[i..i+2].

Pure.

## `le_u32`

```w
pub le_u32 :: fn(b: $B, i: int) -> u32
    requires is_bytes(B) && i >= 0 && i + 4 <= len(b)
```

Returns the u32 stored little-endian at b[i..i+4].

Pure.

## `le_u64`

```w
pub le_u64 :: fn(b: $B, i: int) -> u64
    requires is_bytes(B) && i >= 0 && i + 8 <= len(b)
```

Returns the u64 stored little-endian at b[i..i+8].

Pure.

## `be_u16`

```w
pub be_u16 :: fn(b: $B, i: int) -> u16
    requires is_bytes(B) && i >= 0 && i + 2 <= len(b)
```

Returns the u16 stored big-endian at b[i..i+2].

Pure.

## `be_u32`

```w
pub be_u32 :: fn(b: $B, i: int) -> u32
    requires is_bytes(B) && i >= 0 && i + 4 <= len(b)
```

Returns the u32 stored big-endian at b[i..i+4].

Pure.

## `be_u64`

```w
pub be_u64 :: fn(b: $B, i: int) -> u64
    requires is_bytes(B) && i >= 0 && i + 8 <= len(b)
```

Returns the u64 stored big-endian at b[i..i+8].

Pure.

## `put_le_u16`

```w
pub put_le_u16 :: fn(b: []u8, i: int, x: u16)
    requires i >= 0 && i + 2 <= len(b)
```

Stores x little-endian at b[i..i+2].

## `put_le_u32`

```w
pub put_le_u32 :: fn(b: []u8, i: int, x: u32)
    requires i >= 0 && i + 4 <= len(b)
```

Stores x little-endian at b[i..i+4].

## `put_le_u64`

```w
pub put_le_u64 :: fn(b: []u8, i: int, x: u64)
    requires i >= 0 && i + 8 <= len(b)
```

Stores x little-endian at b[i..i+8].

## `put_be_u16`

```w
pub put_be_u16 :: fn(b: []u8, i: int, x: u16)
    requires i >= 0 && i + 2 <= len(b)
```

Stores x big-endian at b[i..i+2].

## `put_be_u32`

```w
pub put_be_u32 :: fn(b: []u8, i: int, x: u32)
    requires i >= 0 && i + 4 <= len(b)
```

Stores x big-endian at b[i..i+4].

## `put_be_u64`

```w
pub put_be_u64 :: fn(b: []u8, i: int, x: u64)
    requires i >= 0 && i + 8 <= len(b)
```

Stores x big-endian at b[i..i+8].

## `Detail`

```w
pub Detail :: struct {
    pub offset: int     // the offset of the varint's first byte
}
```

Where a varint is wrong: the detail of `uvarint` and `varint`.

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "varint at byte OFFSET: MSG" (no newline).

Errors: the writer's.

## `uvarint`

```w
pub uvarint :: fn(b: $B, i: int) -> (u64, int, Error(Detail))
    requires is_bytes(B) && i >= 0 && i <= len(b)
```

Returns the unsigned LEB128 value at b[i..] and its length in bytes (1
to 10).

Errors: `UnexpectedEof` if b ends inside it; `InvalidData` if it is
longer than 10 bytes or does not fit a u64. Pure.

Example:

```w
buf: [bin.MAX_VARINT]u8
n := bin.put_uvarint(buf[..], 0, 300)
x, m, err := bin.uvarint(buf[..], 0)
assert(n == 2 && err == ok && x == 300 && m == 2)
```

## `varint`

```w
pub varint :: fn(b: $B, i: int) -> (i64, int, Error(Detail))
    requires is_bytes(B) && i >= 0 && i <= len(b)
```

Returns the signed (zigzag) LEB128 value at b[i..] and its length in
bytes: 0, -1, 1, -2, … are stored as the uvarints 0, 1, 2, 3, ….

Errors: as `uvarint`. Pure.

## `MAX_VARINT`

```w
pub MAX_VARINT :: 10
```

The most bytes a varint takes.

## `put_uvarint`

```w
pub put_uvarint :: fn(b: []u8, i: int, x: u64) -> int
    requires i >= 0 && i + MAX_VARINT <= len(b)
```

Stores x as an unsigned LEB128 value at b[i..] and returns its length.

## `put_varint`

```w
pub put_varint :: fn(b: []u8, i: int, x: i64) -> int
    requires i >= 0 && i + MAX_VARINT <= len(b)
```

Stores x as a signed (zigzag) LEB128 value at b[i..] and returns its
length.

