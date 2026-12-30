// std/io: byte streams (spec §18.4). A `Reader` yields bytes and a
// `Writer` takes them; these wrappers call their members. `System` has
// one Reader (`stdin`) and two Writers (`stdout`, `stderr`).
core :: import "std/core"

// A source of bytes (`core.Reader`).
pub Reader :: core.Reader
// A sink of bytes (`core.Writer`).
pub Writer :: core.Writer
// The error of the unsupported streams.
pub Unsupported :: core.Unsupported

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
