# std/str

Strings (spec §18.4). A `string` is an immutable view of valid
UTF-8 bytes; this module converts between strings and bytes, copies,
compares, searches and decodes them, and builds new ones with a
`Builder`.

Errors: `InvalidUtf8`, with a `Utf8Detail`, when bytes are not UTF-8;
`OutOfMemory`.

```w
s, err := str.clone(sys.alloc, "héllo")
assert(err == ok)
defer str.free(sys.alloc, s)
assert(len(s) == 6 && str.starts_with(s, "hé") && unwrap(str.find(s, "llo")) == 3)
r, size := str.decode(s, 1)
assert(r == 'é' && size == 2)
```

Declarations: [`InvalidUtf8`](#invalidutf8) · [`OutOfMemory`](#outofmemory) · [`Utf8Detail`](#utf8detail) · [`from_bytes`](#from_bytes) · [`view_bytes`](#view_bytes) · [`to_bytes`](#to_bytes) · [`clone`](#clone) · [`free`](#free) · [`compare`](#compare) · [`find`](#find) · [`starts_with`](#starts_with) · [`decode`](#decode) · [`Builder`](#builder) · [`builder`](#builder-1) · [`append`](#append) · [`append_rune`](#append_rune) · [`append_int`](#append_int) · [`finish`](#finish) · [`builder_release`](#builder_release)

## `InvalidUtf8`

```w
pub InvalidUtf8 :: core.InvalidUtf8
```

Bytes are not valid UTF-8.

## `OutOfMemory`

```w
pub OutOfMemory :: core.OutOfMemory
```

An allocation failed.

## `Utf8Detail`

```w
pub Utf8Detail :: struct {
    pub offset: int     // byte offset of the first byte of the first invalid sequence
}
```

Where bytes are not UTF-8: the detail of `InvalidUtf8` (spec
std.str.utf8_detail).

## `from_bytes`

```w
pub from_bytes :: fn(a: *Allocator, b: []u8) -> (string, Error(Utf8Detail))
```

Returns a copy of b as a string, in a new allocation from a.

Free the result with `free`. Errors: `InvalidUtf8` if b is not UTF-8,
with the offset of the first invalid sequence; `OutOfMemory`.

Example:

```w
bad := [3]u8.{ 'a', 0xFF, 'b' }
_, err, d := str.from_bytes(sys.alloc, bad[..])
assert(err == str.InvalidUtf8 && d.offset == 1)
```

## `view_bytes`

```w
pub view_bytes :: unsafe fn(b: []u8) -> (string, Error(Utf8Detail))
```

Returns b viewed as a string, without a copy.

The view is valid while b is, and b must not be changed while it is
viewed (hence unsafe). Errors: `InvalidUtf8` as for `from_bytes`.

## `to_bytes`

```w
pub to_bytes :: fn(a: *Allocator, s: string) -> ([]u8, Error)
```

Returns a copy of the bytes of s, in a new allocation from a.

Free the result with `mem.free_slice`. Errors: `OutOfMemory`.

## `clone`

```w
pub clone :: fn(a: *Allocator, s: string) -> (string, Error)
```

Returns a copy of s, in a new allocation from a.

Free the result with `free`. Errors: `OutOfMemory`.

## `free`

```w
pub free :: fn(a: *Allocator, s: string)
```

Frees s, a string allocated from a (by `clone`, `from_bytes` or
`finish`); the empty string is a no-op.

## `compare`

```w
pub compare :: fn(x: string, y: string) -> int
```

Compares x and y byte by byte: a negative number if x sorts first, 0
if they are equal, a positive one if y sorts first.

Pure.

## `find`

```w
pub find :: fn(s: string, sub: string) -> ?int
```

Returns the byte offset of the first occurrence of sub in s, or none.

Cost: O(len(s) * len(sub)). Pure.

## `starts_with`

```w
pub starts_with :: fn(s: string, prefix: string) -> bool
```

Reports whether s begins with prefix.

Pure.

## `decode`

```w
pub decode :: fn(s: string, i: int) -> (r: rune, size: int)
    requires 0 <= i && i < len(s)
```

Returns the code point that starts at byte i of s and its size in bytes
(U+FFFD and 1 if i is inside a code point).

Pure.

## `Builder`

```w
pub Builder :: struct { … }
```

Builds a string piece by piece, in memory from its allocator.

Make one with `builder`; `finish` hands the string over, and
`builder_release` frees what is left.

## `builder`

```w
pub builder :: fn(a: *Allocator) -> Builder
```

Returns an empty Builder that allocates from a; it allocates nothing yet.

Example:

```w
b := str.builder(sys.alloc)
defer str.builder_release(&b)
for i in 0..3 {
    err := str.append_int(&b, i)
    if err == ok { err = str.append(&b, ",") }
    assert(err == ok)
}
s := str.finish(&b)
defer str.free(sys.alloc, s)
assert(s == "0,1,2,")
```

## `append`

```w
pub append :: fn(b: *Builder, s: string) -> Error
```

Appends s to b.

Errors: `OutOfMemory` (b is unchanged).

## `append_rune`

```w
pub append_rune :: fn(b: *Builder, r: rune) -> Error
```

Appends the UTF-8 encoding of r to b.

Errors: `OutOfMemory` (b is unchanged).

## `append_int`

```w
pub append_int :: fn(b: *Builder, x: i64) -> Error
```

Appends x in decimal to b.

Errors: `OutOfMemory` (b is unchanged).

## `finish`

```w
pub finish :: fn(b: *Builder) -> string
```

Returns the built string and leaves b empty.

The string owns b's memory: free it with `free`.

## `builder_release`

```w
pub builder_release :: fn(b: *Builder)
```

Frees b's memory and leaves b empty; b may be used again.

