// std/bufio: buffered streams. An `Input` reads a `Reader` through a
// buffer, so that bytes, lines and small pieces cost no call of the
// source each; an `Output` collects small writes into a buffer and passes
// them on in large ones. The buffers belong to the caller (a stack array
// or an allocation); bufio never allocates.
//
// Errors: `End` at the clean end of the input; `UnexpectedEof` when it
// ends inside what `peek` asks for; `LimitExceeded` when a line does not
// fit the buffer; the source's and destination's errors.
core :: import "std/core"

// A source of bytes (`core.Reader`).
pub Reader :: core.Reader
// A sink of bytes (`core.Writer`).
pub Writer :: core.Writer
// The input is at its end.
pub End :: core.End
// The input ended inside what was asked for.
pub UnexpectedEof :: core.UnexpectedEof
// A line is longer than the buffer.
pub LimitExceeded :: core.LimitExceeded

// A buffered reader (`input`).
pub Input :: struct {
    src: *Reader
    buf: []u8
    lo:  int        // buf[lo..hi] are the bytes read from src and not yet consumed
    hi:  int
    end: bool       // src returned 0
    err: Error      // src failed: returned once the buffer is consumed, and again after
}

// Returns an Input that reads src through buf.
//
// buf belongs to the Input while it is used. A line is at most len(buf)
// bytes long (`read_until`).
pub input :: fn(src: *Reader, buf: []u8) -> Input
    requires len(buf) >= 16
{
    return Input.{ src = src, buf = buf }
}

// Reads once more from the source into the free end of b.buf (after
// moving the unconsumed bytes to the front); false at the end or after an
// error.
fill :: fn(b: *Input) -> bool {
    if b.end || b.err != ok { return false }
    if b.lo > 0 {
        k := b.hi - b.lo
        for i in 0..k { b.buf[i] = b.buf[b.lo + i] }
        b.lo = 0
        b.hi = k
    }
    if b.hi == len(b.buf) { return false }
    n, err := b.src.read(b.src.data, b.buf[b.hi..])
    if err != ok {
        b.err = err
        return false
    }
    if n == 0 {
        b.end = true
        return false
    }
    b.hi += n
    return true
}

// Reads up to len(dst) bytes into dst and returns their count: 0 only at
// the end of the input.
//
// Errors: the source's (once the bytes read before it are consumed).
pub read :: fn(b: *Input, dst: []u8) -> (n: int, err: Error) {
    if len(dst) == 0 { return 0, ok }
    if b.lo == b.hi {
        if b.end || b.err != ok { return 0, b.err }
        if len(dst) >= len(b.buf) {
            // a large read goes to the source directly
            n, err := b.src.read(b.src.data, dst)
            if err != ok { b.err = err }
            if n == 0 && err == ok { b.end = true }
            return n, err
        }
        b.lo = 0
        b.hi = 0
        if !fill(b) { return 0, b.err }
    }
    k := min(len(dst), b.hi - b.lo)
    for i in 0..k { dst[i] = b.buf[b.lo + i] }
    b.lo += k
    return k, ok
}

// Reads one byte.
//
// Errors: `End` at the end of the input; the source's.
pub read_byte :: fn(b: *Input) -> (u8, Error) {
    if b.lo == b.hi && !fill(b) {
        if b.err != ok { return _, b.err }
        return _, End
    }
    c := b.buf[b.lo]
    b.lo += 1
    return c, ok
}

// Returns a view of the next n bytes without consuming them, or of all
// that are left if there are fewer.
//
// The view is valid until the next call on b. Errors: `End` if no byte is
// left, `UnexpectedEof` if fewer than n are; the source's.
pub peek :: fn(b: *Input, n: int) -> ([]u8, Error)
    requires n >= 0 && n <= len(b.buf)
{
    while b.hi - b.lo < n && fill(b) {}
    k := min(n, b.hi - b.lo)
    v := b.buf[b.lo..b.lo + k]
    if k == n { return v, ok }
    if b.err != ok { return v, b.err }
    if k == 0 { return v, End }
    return v, UnexpectedEof
}

// Returns the bytes up to the next delim, without it, and consumes them
// and the delim. The last piece of the input need not end with delim.
//
// The view is valid until the next call on b. Errors: `End` when no byte
// is left; `LimitExceeded` if the buffer fills up without a delim (the
// bytes stay unconsumed, for `read`); the source's.
pub read_until :: fn(b: *Input, delim: u8) -> ([]u8, Error) {
    scanned := 0        // the bytes after b.lo that hold no delim
    while true {
        for i in b.lo + scanned..b.hi {
            if b.buf[i] == delim {
                v := b.buf[b.lo..i]
                b.lo = i + 1
                return v, ok
            }
        }
        scanned = b.hi - b.lo
        if !fill(b) { break }
    }
    if b.hi - b.lo == len(b.buf) { return b.buf[..0], LimitExceeded }
    if b.err != ok { return b.buf[..0], b.err }
    if b.lo == b.hi { return b.buf[..0], End }
    v := b.buf[b.lo..b.hi]
    b.lo = b.hi
    return v, ok
}

// Returns the next line without its LF and the CR before it, if any: as
// `read_until(b, '\n')`, so an LF at the end does not start another line.
//
// The view is valid until the next call on b. Errors: as `read_until`.
pub read_line :: fn(b: *Input) -> ([]u8, Error) {
    v, err := read_until(b, '\n')
    if err == ok && len(v) > 0 && v[len(v) - 1] == '\r' { return v[..len(v) - 1], ok }
    return v, err
}

// Returns a Reader that reads b (as `read`).
//
// b must outlive the Reader.
pub input_reader :: fn(b: *Input) -> Reader {
    return Reader.{ data = to_any(b), read = input_read }
}

input_read :: fn(data: any, buf: []u8) -> (n: int, err: Error) {
    return read(from_any(Input, data), buf)
}

// A buffered writer (`output`).
pub Output :: struct {
    dst: *Writer
    buf: []u8
    n:   int        // buf[..n] are waiting
    err: Error      // the first error of dst: every later call returns it
}

// Returns an Output that writes to dst through buf.
//
// buf belongs to the Output while it is used. Call `flush` at the end.
pub output :: fn(dst: *Writer, buf: []u8) -> Output
    requires len(buf) >= 16
{
    return Output.{ dst = dst, buf = buf }
}

// Writes the waiting bytes of b to its destination.
//
// Errors: the destination's first error, from this call or an earlier
// one (the bytes are then lost).
pub flush :: fn(b: *Output) -> Error {
    if b.err != ok { return b.err }
    if b.n > 0 {
        b.err = b.dst.write(b.dst.data, b.buf[..b.n])
        b.n = 0
    }
    return b.err
}

// Writes bytes to b.
//
// Errors: as `flush`, when the buffer is passed on.
pub write :: fn(b: *Output, bytes: []u8) -> Error {
    if b.err != ok { return b.err }
    if b.n + len(bytes) > len(b.buf) {
        err := flush(b)
        if err != ok { return err }
        if len(bytes) >= len(b.buf) {
            b.err = b.dst.write(b.dst.data, bytes)
            return b.err
        }
    }
    for c, i in bytes { b.buf[b.n + i] = c }
    b.n += len(bytes)
    return ok
}

// Writes s to b.
//
// Errors: as `flush`, when the buffer is passed on.
pub write_str :: fn(b: *Output, s: string) -> Error {
    if b.err != ok { return b.err }
    if b.n + len(s) > len(b.buf) {
        err := flush(b)
        if err != ok { return err }
        if len(s) >= len(b.buf) {
            b.err = b.dst.write_str(b.dst.data, s)
            return b.err
        }
    }
    for i in 0..len(s) { b.buf[b.n + i] = s[i] }
    b.n += len(s)
    return ok
}

// Writes the byte c to b.
//
// Errors: as `flush`, when the buffer is passed on.
pub write_byte :: fn(b: *Output, c: u8) -> Error {
    if b.n == len(b.buf) {
        err := flush(b)
        if err != ok { return err }
    }
    if b.err != ok { return b.err }
    b.buf[b.n] = c
    b.n += 1
    return ok
}

// Returns a Writer that writes to b; flush b at the end.
//
// b must outlive the Writer.
pub output_writer :: fn(b: *Output) -> Writer {
    return Writer.{ data = to_any(b), write = output_write, write_str = output_write_str }
}

output_write :: fn(data: any, bytes: []u8) -> Error { return write(from_any(Output, data), bytes) }
output_write_str :: fn(data: any, s: string) -> Error { return write_str(from_any(Output, data), s) }
