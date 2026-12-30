// std/io: byte streams (spec §18.4). A `Reader` yields bytes and a
// `Writer` takes them; these wrappers call their members. `System` has
// one Reader (`stdin`) and two Writers (`stdout`, `stderr`). Helpers read
// exactly n bytes or everything, copy a stream, and adapt a slice and a
// `list.List(u8)` to a Reader and a Writer.
//
// Errors: the streams' own; `End` and `UnexpectedEof` when a stream ends
// before or inside what is read; `LimitExceeded`; `OutOfMemory`.
core :: import "std/core"
mem  :: import "std/mem"
list :: import "std/list"
raw  :: import "std/raw"

// A source of bytes (`core.Reader`).
pub Reader :: core.Reader
// A sink of bytes (`core.Writer`).
pub Writer :: core.Writer
// The error of the unsupported streams.
pub Unsupported :: core.Unsupported
// A stream ended before the first byte of what was read.
pub End :: core.End
// A stream ended inside what was read.
pub UnexpectedEof :: core.UnexpectedEof
// A stream holds more than the limit given.
pub LimitExceeded :: core.LimitExceeded

// Reads up to len(buf) bytes into buf and returns their count, which is
// 0 at the end of the stream (and may be less than len(buf) before it).
pub read :: fn(r: *Reader, buf: []u8) -> (n: int, err: Error) {
    return r.read(r.data, buf)
}

// Writes all of bytes to w, or fails.
pub write :: fn(w: *Writer, bytes: []u8) -> Error {
    return w.write(w.data, bytes)
}

// Writes all of s to w, or fails.
pub write_str :: fn(w: *Writer, s: string) -> Error {
    return w.write_str(w.data, s)
}

// Returns a Reader whose read fails with `Unsupported`; data is its
// `data` (std.cap.unsupported).
pub unsupported_reader :: fn(data: any) -> Reader {
    return Reader.{ data = data, read = no_read }
}

// Returns a Writer whose members fail with `Unsupported`; data is its
// `data` (std.cap.unsupported).
pub unsupported_writer :: fn(data: any) -> Writer {
    return Writer.{ data = data, write = no_write, write_str = no_write_str }
}

no_read :: fn(data: any, buf: []u8) -> (n: int, err: Error) { return 0, Unsupported }
no_write :: fn(data: any, bytes: []u8) -> Error { return Unsupported }
no_write_str :: fn(data: any, s: string) -> Error { return Unsupported }

// Reads exactly len(buf) bytes into buf.
//
// Errors: `End` if r is at its end (no byte was read), `UnexpectedEof`
// if it ends after some, and r's errors; buf is then partly written.
pub read_full :: fn(r: *Reader, buf: []u8) -> Error {
    n := 0
    while n < len(buf) {
        k, err := r.read(r.data, buf[n..])
        if err != ok { return err }
        if k == 0 {
            if n == 0 { return End }
            return UnexpectedEof
        }
        n += k
    }
    return ok
}

// Reads r to its end and returns its bytes, in a new allocation from a.
//
// Free the result with `mem.free_slice`. Errors: `LimitExceeded` if r
// holds more than limit bytes, r's errors, `OutOfMemory`; nothing stays
// allocated then. Cost: O(n) amortised, at most about 3n bytes at a time.
pub read_all :: fn(r: *Reader, a: *Allocator, limit: int) -> ([]u8, Error)
    requires limit >= 0
{
    buf: []u8
    n := 0
    while true {
        if n == len(buf) {
            if n > limit {
                mem.free_slice(a, buf)
                return _, LimitExceeded
            }
            b, err := mem.grow(a, buf, min(max(2 * n, 512), limit + 1), 0)
            if err != ok {
                mem.free_slice(a, buf)
                return _, err
            }
            buf = b
        }
        k, err := r.read(r.data, buf[n..])
        if err != ok {
            mem.free_slice(a, buf)
            return _, err
        }
        if k == 0 { break }
        n += k
    }
    if n == 0 {
        mem.free_slice(a, buf)
        return []u8.{}, ok
    }
    return buf[..n], ok
}

// Copies src to its end into dst through buf, and returns the number of
// bytes copied.
//
// Errors: the streams' errors; the count is then what was written.
pub copy :: fn(dst: *Writer, src: *Reader, buf: []u8) -> (n: int, err: Error)
    requires len(buf) > 0
{
    n := 0
    while true {
        k, err := src.read(src.data, buf)
        if err != ok { return n, err }
        if k == 0 { return n, ok }
        err = dst.write(dst.data, buf[..k])
        if err != ok { return n, err }
        n += k
    }
    return n, ok
}

// Returns a Writer that keeps nothing and adds the number of bytes
// written to it to count.*.
//
// count must outlive the Writer.
pub discard :: fn(count: *int) -> Writer {
    return Writer.{ data = to_any(count), write = discard_write, write_str = discard_write_str }
}

discard_write :: fn(data: any, bytes: []u8) -> Error {
    from_any(int, data).* += len(bytes)
    return ok
}

discard_write_str :: fn(data: any, s: string) -> Error {
    from_any(int, data).* += len(s)
    return ok
}

// The state of a Reader over a slice (`bytes_reader`): the zero value
// with b set reads b from its start.
pub BytesReader :: struct {
    pub b:   []u8   // the bytes to read (a view)
    pub pos: int    // the offset of the next byte to read
}

// Returns a Reader that reads the bytes of br.b from br.pos on.
//
// br must outlive the Reader.
pub bytes_reader :: fn(br: *BytesReader) -> Reader {
    return Reader.{ data = to_any(br), read = bytes_read }
}

bytes_read :: fn(data: any, buf: []u8) -> (n: int, err: Error) {
    br := from_any(BytesReader, data)
    k := min(len(buf), len(br.b) - br.pos)
    mem.copy(buf, br.b[br.pos..br.pos + k])
    br.pos += k
    return k, ok
}

// Returns a Writer that appends what is written to l.
//
// l must outlive the Writer. Errors: `OutOfMemory` (l is unchanged).
pub list_writer :: fn(l: *list.List(u8)) -> Writer {
    return Writer.{ data = to_any(l), write = list_write, write_str = list_write_str }
}

list_write :: fn(data: any, bytes: []u8) -> Error {
    return list.push_slice(from_any(list.List(u8), data), bytes)
}

list_write_str :: fn(data: any, s: string) -> Error {
    if len(s) == 0 { return ok }
    b: []u8
    unsafe { b = raw.make_slice(u8, raw.string_block(s), len(s)) }     // read only
    return list.push_slice(from_any(list.List(u8), data), b)
}
