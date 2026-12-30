# std/io

Byte streams (spec §18.4). A `Reader` yields bytes and a
`Writer` takes them; these wrappers call their members. `System` has
one Reader (`stdin`) and two Writers (`stdout`, `stderr`).

```w
err := io.write_str(sys.stdout, "hello\n")
assert(err == ok)
```

Declarations: [`Reader`](#reader) · [`Writer`](#writer) · [`Unsupported`](#unsupported) · [`read`](#read) · [`write`](#write) · [`write_str`](#write_str) · [`unsupported_reader`](#unsupported_reader) · [`unsupported_writer`](#unsupported_writer)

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

## `read`

```w
pub read :: fn(r: *Reader, buf: []u8) -> (n: int, err: Error)
```

Reads up to len(buf) bytes into buf and returns their count, which is
0 at the end of the stream (and may be less than len(buf) before it).

## `write`

```w
pub write :: fn(w: *Writer, bytes: []u8) -> Error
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
bytes := [2]u8.{ 1, 2 }
err = io.write(&w, bytes[..])
assert(err == io.Unsupported)
```

