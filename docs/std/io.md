# std/io

Byte streams (spec §18.4). A `Reader` yields bytes and a
`Writer` takes them; these wrappers call their members. `System` has
one Reader (`stdin`) and two Writers (`stdout`, `stderr`). Helpers read
exactly n bytes or everything, copy a stream, and adapt a slice and a
`list.List(u8)` to a Reader and a Writer.

Errors: the streams' own; `End` and `UnexpectedEof` when a stream ends
before or inside what is read; `LimitExceeded`; `OutOfMemory`.

```w
err := io.write_str(sys.stdout, "hello\n")
assert(err == ok)
```

Declarations: [`Reader`](#reader) · [`Writer`](#writer) · [`Unsupported`](#unsupported) · [`End`](#end) · [`UnexpectedEof`](#unexpectedeof) · [`LimitExceeded`](#limitexceeded) · [`read`](#read) · [`write`](#write) · [`write_str`](#write_str) · [`unsupported_reader`](#unsupported_reader) · [`unsupported_writer`](#unsupported_writer) · [`read_full`](#read_full) · [`read_all`](#read_all) · [`copy`](#copy) · [`count_writer`](#count_writer) · [`BytesReader`](#bytesreader) · [`bytes_reader`](#bytes_reader) · [`list_writer`](#list_writer)

## `Reader`

```w
pub Reader :: core.Reader
```

A source of bytes (`core.Reader`).

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`).

## `Unsupported`

```w
pub Unsupported :: core.Unsupported
```

The error of the unsupported streams.

## `End`

```w
pub End :: core.End
```

A stream ended before the first byte of what was read.

## `UnexpectedEof`

```w
pub UnexpectedEof :: core.UnexpectedEof
```

A stream ended inside what was read.

## `LimitExceeded`

```w
pub LimitExceeded :: core.LimitExceeded
```

A stream holds more than the limit given.

## `read`

```w
pub read :: fn(r: *Reader, buf: []u8) -> (n: int, err: Error)
```

Reads up to len(buf) bytes into buf and returns their count, which is
0 at the end of the stream (and may be less than len(buf) before it).

## `write`

```w
pub write :: fn(w: *Writer, data: []u8) -> Error
```

Writes all of bytes to w, or fails.

## `write_str`

```w
pub write_str :: fn(w: *Writer, s: string) -> Error
```

Writes all of s to w, or fails.

## `unsupported_reader`

```w
pub unsupported_reader :: fn(data: any) -> Reader
```

Returns a Reader whose read fails with `Unsupported`; data is its
`data` (std.cap.unsupported).

## `unsupported_writer`

```w
pub unsupported_writer :: fn(data: any) -> Writer
```

Returns a Writer whose members fail with `Unsupported`; data is its
`data` (std.cap.unsupported).

Example:

```w
// A Writer that counts the bytes written to it, built from
// io.unsupported_writer.
count_str :: fn(data: any, s: string) -> Error {
    from_any(int, data).* += len(s)
    return ok
}

n := 0
w := io.unsupported_writer(to_any(&n))
w.write_str = count_str
err := io.write_str(&w, "four")
assert(err == ok && n == 4)
bs := [2]u8.{ 1, 2 }
err = io.write(&w, bs[..])
assert(err == io.Unsupported)
```

## `read_full`

```w
pub read_full :: fn(r: *Reader, buf: []u8) -> Error
```

Reads exactly len(buf) bytes into buf.

Errors: `End` if r is at its end (no byte was read), `UnexpectedEof`
if it ends after some, and r's errors; buf is then partly written.

## `read_all`

```w
pub read_all :: fn(r: *Reader, a: *Allocator, limit: int) -> ([]u8, Error)
    requires limit >= 0
```

Reads r to its end and returns its bytes, in a new allocation from a.

Free the result with `mem.free_slice`. Errors: `LimitExceeded` if r
holds more than limit bytes, r's errors, `OutOfMemory`; nothing stays
allocated then. Cost: O(n) amortised, at most about 3n bytes at a time.

Example:

```w
data := [5]u8.{ 'h', 'e', 'l', 'l', 'o' }
src := io.BytesReader.{ b = data[..] }
r := io.bytes_reader(&src)
all, err := io.read_all(&r, sys.alloc, 1 << 20)
assert(err == ok && len(all) == 5)
mem.free_slice(sys.alloc, all)
```

## `copy`

```w
pub copy :: fn(dst: *Writer, src: *Reader, buf: []u8) -> (n: int, err: Error)
    requires len(buf) > 0
```

Copies src to its end into dst through buf, and returns the number of
bytes copied.

Errors: the streams' errors; the count is then what was written.

## `count_writer`

```w
pub count_writer :: fn(count: *int) -> Writer
```

Returns a Writer that keeps nothing and adds the number of bytes
written to it to count.*.

count must outlive the Writer.

Example:

```w
n := 0
w := io.count_writer(&n)
err := io.write_str(&w, "twelve bytes")
assert(err == ok && n == 12)
```

## `BytesReader`

```w
pub BytesReader :: struct {
    pub b:   []u8   // the bytes to read (a view)
    pub pos: int    // the offset of the next byte to read
}
```

The state of a Reader over a slice (`bytes_reader`): the zero value
with b set reads b from its start.

## `bytes_reader`

```w
pub bytes_reader :: fn(br: *BytesReader) -> Reader
```

Returns a Reader that reads the bytes of br.b from br.pos on.

br must outlive the Reader.

## `list_writer`

```w
pub list_writer :: fn(l: *list.List(u8)) -> Writer
```

Returns a Writer that appends what is written to l.

l must outlive the Writer. Errors: `OutOfMemory` (l is unchanged).

Example:

```w
l: list.List(u8) = list.init(sys.alloc)
defer list.release(&l)
w := io.list_writer(&l)
err := io.write_str(&w, "abc")
assert(err == ok && list.count(&l) == 3)
```

