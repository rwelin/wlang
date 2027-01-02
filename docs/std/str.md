# std/str

Strings (spec §18.4). A `string` is an immutable view of valid
UTF-8 bytes; this module converts between strings and bytes, copies,
compares, searches, splits and decodes them, parses numbers, and builds
new strings with a `Builder`.

Errors: `InvalidUtf8` when bytes are not UTF-8; `InvalidData` when a
number is malformed and `LimitExceeded` when it is out of range; each
with a `Detail`, the byte offset where the input is wrong. `OutOfMemory`.

```w
s, err := str.clone(sys.alloc, "héllo")
assert(err == ok)
defer str.free(sys.alloc, s)
assert(len(s) == 6 && str.starts_with(s, "hé") && unwrap(str.find(s, "llo")) == 3)
r, size := str.decode(s, 1)
assert(r == 'é' && size == 2)
```

Declarations: [`InvalidUtf8`](#invalidutf8) · [`InvalidData`](#invaliddata) · [`LimitExceeded`](#limitexceeded) · [`Writer`](#writer) · [`Detail`](#detail) · [`show`](#show) · [`from_bytes`](#from_bytes) · [`view_bytes`](#view_bytes) · [`to_bytes`](#to_bytes) · [`clone`](#clone) · [`free`](#free) · [`compare`](#compare) · [`find`](#find) · [`starts_with`](#starts_with) · [`decode`](#decode) · [`Builder`](#builder) · [`builder`](#builder-1) · [`append`](#append) · [`append_rune`](#append_rune) · [`append_int`](#append_int) · [`encode_rune`](#encode_rune) · [`finish`](#finish) · [`builder_writer`](#builder_writer) · [`builder_len`](#builder_len) · [`builder_reset`](#builder_reset) · [`builder_release`](#builder_release) · [`parse_int`](#parse_int) · [`parse_uint`](#parse_uint) · [`parse_float`](#parse_float) · [`ends_with`](#ends_with) · [`find_last`](#find_last) · [`count`](#count) · [`cut`](#cut) · [`trim`](#trim) · [`trim_prefix`](#trim_prefix) · [`trim_suffix`](#trim_suffix) · [`Split`](#split) · [`split`](#split-1) · [`split_next`](#split_next) · [`Fields`](#fields) · [`fields`](#fields-1) · [`fields_next`](#fields_next) · [`Lines`](#lines) · [`lines`](#lines-1) · [`lines_next`](#lines_next) · [`rune_count`](#rune_count) · [`valid_utf8`](#valid_utf8) · [`equal_fold_ascii`](#equal_fold_ascii) · [`to_lower_ascii`](#to_lower_ascii) · [`to_upper_ascii`](#to_upper_ascii) · [`join`](#join) · [`replace`](#replace)

## `InvalidUtf8`

```w
pub InvalidUtf8 :: core.InvalidUtf8
```

Bytes are not valid UTF-8.

## `InvalidData`

```w
pub InvalidData :: core.InvalidData
```

A number to parse is malformed.

## `LimitExceeded`

```w
pub LimitExceeded :: core.LimitExceeded
```

A number to parse does not fit its type.

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `Detail`

```w
pub Detail :: struct {
    pub offset: int         // byte offset in the input (see the function)
    pub expected: string    // what the input should have had there, or "" (a static text)
}
```

Where the input is wrong: the detail of every error of this module but
`OutOfMemory` (spec std.str.detail).

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "byte OFFSET: MSG", for example
"byte 3: invalid UTF-8", or as "byte OFFSET: expected EXPECTED" when
d.expected is not "" (spec std.str.detail).

No newline is written. Errors: the writer's.

Example:

```w
_, err, d := str.parse_uint("12a", 10)
if err != ok {
    e := str.show(sys.stdout, err, d)       // "byte 2: expected a digit or the end"
    assert(e == ok)
}
```

## `from_bytes`

```w
pub from_bytes :: fn(a: *Allocator, b: []u8) -> (string, Error(Detail))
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
pub view_bytes :: unsafe fn(b: []u8) -> (string, Error(Detail))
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

## `encode_rune`

```w
pub encode_rune :: fn(dst: []u8, r: rune) -> int
    requires len(dst) >= 4
```

Writes the UTF-8 encoding of r (1 to 4 bytes) to the start of dst and
returns its length.

## `finish`

```w
pub finish :: fn(b: *Builder) -> string
```

Returns the built string and leaves b empty.

The string owns b's memory: free it with `free`. A `builder_release`
afterwards does nothing, so `defer str.builder_release(&b)` right after
`builder` frees b on every early return and is harmless after `finish`.

## `builder_writer`

```w
pub builder_writer :: fn(b: *Builder) -> Writer
```

Returns a Writer that appends to b, and both members fail with
`OutOfMemory` as `append` does (b is unchanged).

`write` takes bytes, which may split a UTF-8 sequence: it fails with
`InvalidUtf8` (and appends none of them) unless the bytes written so far
are UTF-8 or end in a sequence that is valid as far as it goes. The next
`write` may complete that sequence; anything else (another append,
`write_str`, `finish`) ends it, and then it is U+FFFD. `builder_len`
counts its bytes.

b must outlive the Writer.

## `builder_len`

```w
pub builder_len :: fn(b: *Builder) -> int
```

Returns the number of bytes appended to b so far.

Pure.

## `builder_reset`

```w
pub builder_reset :: fn(b: *Builder)
```

Empties b and keeps its memory for reuse.

## `builder_release`

```w
pub builder_release :: fn(b: *Builder)
```

Frees b's memory and leaves b empty; b may be used again.

## `parse_int`

```w
pub parse_int :: fn(s: string, base: int) -> (i64, Error(Detail))
    requires base >= 2 && base <= 36
```

Returns the value of s, digits in base 2 to 36 (0-9, then letters of
either case) after an optional sign "+" or "-", as an i64.

There is no prefix ("0x") and no "_". Errors: `InvalidData` at the
first byte that does not belong (at len(s) if s ends before a digit);
`LimitExceeded` at the digit at which the value leaves the range of
i64.

Pure.

Example:

```w
v, err := str.parse_int("-42", 10)
assert(err == ok && v == -42)
x, e2 := str.parse_int("ff", 16)
assert(e2 == ok && x == 255)
_, e3, d := str.parse_int("12x", 10)
assert(e3 == str.InvalidData && d.offset == 2)
```

## `parse_uint`

```w
pub parse_uint :: fn(s: string, base: int) -> (u64, Error(Detail))
    requires base >= 2 && base <= 36
```

Returns the value of s, digits in base 2 to 36 (0-9, then letters of
either case), as a u64.

There is no sign, no prefix and no "_". Errors: `InvalidData` at the
first byte that is not a digit (at 0 if s is empty); `LimitExceeded` at
the digit at which the value exceeds the range of u64.

Pure.

## `parse_float`

```w
pub parse_float :: fn(s: string) -> (f64, Error(Detail))
```

Returns the f64 nearest to the decimal number s, ties to even: exactly
the value of the same text as a W float literal (spec
std.str.parse_float).

The syntax is an optional sign "+" or "-", then digits with an optional
"." (digits on at least one side), then an optional exponent "e" or "E"
with an optional sign and digits; or "inf" or "nan" after the optional
sign. This reads every output of `fmt.write_float` back exactly. A
value too small for a subnormal is a zero of the sign. Errors:
`InvalidData` at the first byte that does not belong (at len(s) if the
text ends too early); `LimitExceeded` (at 0) if the value rounds to an
infinity.

Example:

```w
x, err := str.parse_float("2.5e-3")
assert(err == ok && x == 0.0025)
_, e2, d := str.parse_float("1e999")
assert(e2 == str.LimitExceeded && d.offset == 0)
```

## `ends_with`

```w
pub ends_with :: fn(s: string, suffix: string) -> bool
```

Reports whether s ends with suffix.

Pure.

## `find_last`

```w
pub find_last :: fn(s: string, sub: string) -> ?int
```

Returns the byte offset of the last occurrence of sub in s, or none.

Cost: O(len(s) * len(sub)). Pure.

## `count`

```w
pub count :: fn(s: string, sub: string) -> int
    requires len(sub) > 0
```

Returns the number of non-overlapping occurrences of sub in s, counted
from the start.

Cost: O(len(s) * len(sub)). Pure.

## `cut`

```w
pub cut :: fn(s: string, sep: string) -> (before: string, after: string, found: bool)
```

Splits s around the first occurrence of sep: the text before it, the
text after it, and true; or s, "" and false if sep does not occur.

Both strings are views into s. Pure.

Example:

```w
key, value, found := str.cut("name=W", "=")
assert(found && key == "name" && value == "W")
```

## `trim`

```w
pub trim :: fn(s: string) -> string
```

Returns s without its leading and trailing ASCII white space (space,
tab, LF, VT, FF, CR).

The result is a view into s. Pure.

## `trim_prefix`

```w
pub trim_prefix :: fn(s: string, prefix: string) -> string
```

Returns s without prefix if it starts with it, otherwise s.

The result is a view into s. Pure.

## `trim_suffix`

```w
pub trim_suffix :: fn(s: string, suffix: string) -> string
```

Returns s without suffix if it ends with it, otherwise s.

The result is a view into s. Pure.

## `Split`

```w
pub Split :: struct { … }
```

An iterator over the pieces of a string between the occurrences of a
separator (`split`).

## `split`

```w
pub split :: fn(s: string, sep: string) -> Split
    requires len(sep) > 0
```

Returns an iterator over the pieces of s separated by sep: one more
piece than sep occurs in s, so "" yields one empty piece and "a," the
pieces "a" and "".

The pieces are views into s.

Example:

```w
it := str.split("a,b,,c", ",")
n := 0
while piece := str.split_next(&it) { n += 1 }
assert(n == 4)
```

## `split_next`

```w
pub split_next :: fn(it: *Split) -> ?string
```

Returns the next piece of it, or none after the last one.

## `Fields`

```w
pub Fields :: struct { … }
```

An iterator over the fields of a string (`fields`).

## `fields`

```w
pub fields :: fn(s: string) -> Fields
```

Returns an iterator over the fields of s: its maximal runs of bytes that
are not ASCII white space (as for `trim`). "" and "  " have none.

The fields are views into s.

## `fields_next`

```w
pub fields_next :: fn(it: *Fields) -> ?string
```

Returns the next field of it, or none after the last one.

## `Lines`

```w
pub Lines :: struct { … }
```

An iterator over the lines of a string (`lines`).

## `lines`

```w
pub lines :: fn(s: string) -> Lines
```

Returns an iterator over the lines of s, each without its LF and the CR
before it, if any. A final line need not end with LF, and an LF at the
end of s does not start another line: "a\nb\n" and "a\r\nb" both have
the lines "a" and "b", and "" has none.

The lines are views into s.

Example:

```w
it := str.lines("one\r\ntwo\n")
n := 0
while line := str.lines_next(&it) { n += len(line) }
assert(n == 6)
```

## `lines_next`

```w
pub lines_next :: fn(it: *Lines) -> ?string
```

Returns the next line of it, or none after the last one.

## `rune_count`

```w
pub rune_count :: fn(s: string) -> int
```

Returns the number of code points of s.

Pure.

## `valid_utf8`

```w
pub valid_utf8 :: fn(b: []u8) -> bool
```

Reports whether b is valid UTF-8 (as `from_bytes` checks it).

Pure.

## `equal_fold_ascii`

```w
pub equal_fold_ascii :: fn(x: string, y: string) -> bool
```

Reports whether x and y are equal when ASCII letters are compared
without case; other bytes must be equal.

Pure.

## `to_lower_ascii`

```w
pub to_lower_ascii :: fn(a: *Allocator, s: string) -> (string, Error)
```

Returns a copy of s with the ASCII letters A-Z changed to a-z, in a new
allocation from a.

Free the result with `free`. Errors: `OutOfMemory`.

## `to_upper_ascii`

```w
pub to_upper_ascii :: fn(a: *Allocator, s: string) -> (string, Error)
```

Returns a copy of s with the ASCII letters a-z changed to A-Z, in a new
allocation from a.

Free the result with `free`. Errors: `OutOfMemory`.

## `join`

```w
pub join :: fn(a: *Allocator, parts: []string, sep: string) -> (string, Error)
```

Returns the strings of parts with sep between each two, in a new
allocation from a.

Free the result with `free`. Errors: `OutOfMemory`.

## `replace`

```w
pub replace :: fn(a: *Allocator, s: string, old: string, new: string) -> (string, Error)
    requires len(old) > 0
```

Returns a copy of s in which every non-overlapping occurrence of old,
counted from the start, is replaced by new, in a new allocation from a.

Free the result with `free`. Errors: `OutOfMemory`.

