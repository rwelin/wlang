# std/encoding/utf16

UTF-16 (RFC 2781). It is the encoding of text in
16-bit code units that Windows, Java and JavaScript strings use: code points
below U+10000 are one unit, the others a surrogate pair. Strings convert
to units and back; decoding rejects unpaired surrogates.

Errors: `InvalidData` at an unpaired surrogate, with a `Detail`;
`OutOfMemory`.

```w
units, err := utf16.encode(sys.alloc, "a\u{1F600}")
assert(err == ok && len(units) == 3 && units[1] == 0xD83D)
s, e2 := utf16.decode(sys.alloc, units)
assert(e2 == ok && s == "a\u{1F600}")
str.free(sys.alloc, s)
mem.free_slice(sys.alloc, units)
```

Declarations: [`InvalidData`](#invaliddata) · [`Writer`](#writer) · [`Detail`](#detail) · [`show`](#show) · [`encoded_len`](#encoded_len) · [`encode_into`](#encode_into) · [`encode`](#encode) · [`decode`](#decode)

## `InvalidData`

```w
pub InvalidData :: core.InvalidData
```

A unit is a surrogate without its partner.

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `Detail`

```w
pub Detail :: struct {
    pub index: int      // the index of the unpaired surrogate
}
```

Where the input is wrong: the detail of `decode`.

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "utf16: unit INDEX: MSG" (no
newline).

Errors: the writer's.

## `encoded_len`

```w
pub encoded_len :: fn(s: string) -> int
```

Returns the number of UTF-16 units that encode s.

Pure.

## `encode_into`

```w
pub encode_into :: fn(dst: []u16, s: string) -> int
    requires len(dst) >= encoded_len(s)
```

Writes the UTF-16 units of s to the start of dst and returns their
number.

## `encode`

```w
pub encode :: fn(a: *Allocator, s: string) -> ([]u16, Error)
```

Returns the UTF-16 units of s, in a new allocation from a.

Free them with `mem.free_slice`. Errors: `OutOfMemory`.

## `decode`

```w
pub decode :: fn(a: *Allocator, src: []u16) -> (string, Error(Detail))
```

Returns the text of the UTF-16 units src, in a new allocation from a.

Free it with `str.free`. Errors: `InvalidData` at the first surrogate
without its partner (nothing is allocated then); `OutOfMemory`.

