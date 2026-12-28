// std/io (spec §18.4). STAGE-0 STUB (bodies forward to the capability).
core :: import "std/core"

pub Reader :: core.Reader
pub Writer :: core.Writer

pub read :: fn(r: *Reader, buf: []u8) -> (n: int, err: Error) {
    return r.read(r.data, buf)
}

pub write :: fn(w: *Writer, bytes: []u8) -> Error {
    return w.write(w.data, bytes)
}

pub write_str :: fn(w: *Writer, s: string) -> Error {
    return w.write_str(w.data, s)
}
