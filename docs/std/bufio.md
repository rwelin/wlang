# std/bufio

Buffered streams. An `Input` reads a `Reader` through a
buffer, so that bytes, lines and small pieces cost no call of the
source each; an `Output` collects small writes into a buffer and passes
them on in large ones. The buffers belong to the caller (a stack array
or an allocation); bufio never allocates.

Errors: `End` at the clean end of the input; `UnexpectedEof` when it
ends inside what `peek` asks for; `LimitExceeded` when a line does not
fit the buffer; the source's and destination's errors.

```w
text := [12]u8.{ 'o', 'n', 'e', '\n', 't', 'w', 'o', '\r', '\n', 's', 'i', 'x' }
src := io.BytesReader.{ b = text[..] }
r := io.bytes_reader(&src)
storage: [4096]u8
inp := bufio.input(&r, storage[..])
lines := 0
while true {
    line, err := bufio.read_line(&inp)
    if err == bufio.End { break }
    assert(err == ok && len(line) == 3)
    lines += 1
}
assert(lines == 3)
```

Declarations: [`Reader`](#reader) · [`Writer`](#writer) · [`End`](#end) · [`UnexpectedEof`](#unexpectedeof) · [`LimitExceeded`](#limitexceeded) · [`Input`](#input) · [`input`](#input-1) · [`read`](#read) · [`read_byte`](#read_byte) · [`peek`](#peek) · [`read_until`](#read_until) · [`read_line`](#read_line) · [`input_reader`](#input_reader) · [`Output`](#output) · [`output`](#output-1) · [`flush`](#flush) · [`write`](#write) · [`write_str`](#write_str) · [`write_byte`](#write_byte) · [`output_writer`](#output_writer)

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

## `End`

```w
pub End :: core.End
```

The input is at its end.

## `UnexpectedEof`

```w
pub UnexpectedEof :: core.UnexpectedEof
```

The input ended inside what was asked for.

## `LimitExceeded`

```w
pub LimitExceeded :: core.LimitExceeded
```

A line is longer than the buffer.

## `Input`

```w
pub Input :: struct { … }
```

A buffered reader (`input`).

## `input`

```w
pub input :: fn(src: *Reader, buf: []u8) -> Input
    requires len(buf) >= 16
```

Returns an Input that reads src through buf.

buf belongs to the Input while it is used. A line is at most
len(buf) - 1 bytes long, without its delimiter, whether it has one or
is the last (`read_until`).

## `read`

```w
pub read :: fn(b: *Input, dst: []u8) -> (n: int, err: Error)
```

Reads up to len(dst) bytes into dst and returns their count: 0 only at
the end of the input.

Errors: the source's (once the bytes read before it are consumed).

## `read_byte`

```w
pub read_byte :: fn(b: *Input) -> (u8, Error)
```

Reads one byte.

Errors: `End` at the end of the input; the source's.

## `peek`

```w
pub peek :: fn(b: *Input, n: int) -> ([]u8, Error)
    requires n >= 0 && n <= len(b.buf)
```

Returns a view of the next n bytes without consuming them, or of all
that are left if there are fewer.

The view is valid until the next call on b. Errors: `End` if no byte is
left, `UnexpectedEof` if fewer than n are; the source's.

## `read_until`

```w
pub read_until :: fn(b: *Input, delim: u8) -> ([]u8, Error)
```

Returns the bytes up to the next delim, without it, and consumes them
and the delim. The last piece of the input need not end with delim.

The view is valid until the next call on b. Errors: `End` when no byte
is left; `LimitExceeded` if the buffer fills up without a delim, so
for a piece of len(b.buf) bytes or more (they stay unconsumed, for
`read`); the source's.

## `read_line`

```w
pub read_line :: fn(b: *Input) -> ([]u8, Error)
```

Returns the next line without its LF and the CR before it, if any: as
`read_until(b, '\n')`, so an LF at the end does not start another line.

The view is valid until the next call on b. Errors: as `read_until`.

## `input_reader`

```w
pub input_reader :: fn(b: *Input) -> Reader
```

Returns a Reader that reads b (as `read`).

b must outlive the Reader.

## `Output`

```w
pub Output :: struct { … }
```

A buffered writer (`output`).

## `output`

```w
pub output :: fn(dst: *Writer, buf: []u8) -> Output
    requires len(buf) >= 16
```

Returns an Output that writes to dst through buf.

buf belongs to the Output while it is used. Call `flush` at the end.

Example:

```w
storage: [4096]u8
out := bufio.output(sys.stdout, storage[..])
for i in 0..3 {
    _ = bufio.write_str(&out, "")      // small writes cost no system call each
}
err := bufio.flush(&out)            // one write, and the first error of all
assert(err == ok)
```

## `flush`

```w
pub flush :: fn(b: *Output) -> Error
```

Writes the waiting bytes of b to its destination.

Errors: the destination's first error, from this call or an earlier
one (the bytes are then lost).

## `write`

```w
pub write :: fn(b: *Output, data: []u8) -> Error
```

Writes bytes to b.

Errors: as `flush`, when the buffer is passed on.

## `write_str`

```w
pub write_str :: fn(b: *Output, s: string) -> Error
```

Writes s to b.

Errors: as `flush`, when the buffer is passed on.

## `write_byte`

```w
pub write_byte :: fn(b: *Output, c: u8) -> Error
```

Writes the byte c to b.

Errors: as `flush`, when the buffer is passed on.

## `output_writer`

```w
pub output_writer :: fn(b: *Output) -> Writer
```

Returns a Writer that writes to b; flush b at the end.

b must outlive the Writer.

