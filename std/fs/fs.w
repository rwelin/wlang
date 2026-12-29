// std/fs (spec §18.4).
core :: import "std/core"
raw :: import "std/raw"
str :: import "std/str"

pub Fs       :: core.Fs
pub File     :: core.File
pub OpenMode :: core.OpenMode
pub NotFound :: core.NotFound
Writer       :: core.Writer

pub Detail   :: core.FsDetail
pub Op       :: core.FsOp

pub open :: fn(f: *Fs, path: string, mode: OpenMode) -> (File, Error(Detail)) {
    return f.open(f.data, path, mode)
}
pub close :: fn(f: *Fs, file: File) -> Error(Detail) {
    return f.close(f.data, file)
}
pub read :: fn(f: *Fs, file: File, buf: []u8) -> (n: int, err: Error(Detail)) {
    return f.read(f.data, file, buf)
}
pub write :: fn(f: *Fs, file: File, bytes: []u8) -> Error(Detail) {
    return f.write(f.data, file, bytes)
}

// spec std.fs.detail: the failing step, the path argument, the step's os.
step :: fn(op: Op, path: string, d: Detail) -> Detail {
    return Detail.{ op = op, path = path, os = d.os }
}

pub read_all :: fn(f: *Fs, a: *Allocator, path: string) -> ([]u8, Error(Detail)) {
    file, err, d := open(f, path, .read)
    if err != ok { return _, err, step(.open, path, d) }
    defer _ = close(f, file)
    n, err2, d2 := f.size(f.data, file)
    if err2 != ok { return _, err2, step(.size, path, d2) }
    empty: []u8
    if n == 0 { return empty, ok }
    blk := raw.Block.{}
    unsafe {
        blk, err = a.alloc(a.data, n, 1)
    }
    if err != ok { return _, err, Detail.{ op = .read, path = path } }
    buf: []u8
    unsafe { buf = raw.make_slice(u8, blk, n) }
    got := 0
    while got < n {
        k, e, d3 := read(f, file, buf[got..])
        if e != ok || k == 0 {
            unsafe { a.free(a.data, blk) }
            if e != ok { return _, e, step(.read, path, d3) }
            return _, core.IoFailure, Detail.{ op = .read, path = path }
        }
        got += k
    }
    return buf, ok
}
pub write_all :: fn(f: *Fs, path: string, bytes: []u8) -> Error(Detail) {
    file, err, d := open(f, path, .write_create)
    if err != ok { return err, step(.open, path, d) }
    err, d = write(f, file, bytes)
    cerr, cd := close(f, file)
    if err != ok { return err, step(.write, path, d) }
    if cerr != ok { return cerr, step(.close, path, cd) }
    return ok
}
pub list_dir :: fn(f: *Fs, a: *Allocator, path: string) -> ([]string, Error(Detail)) {
    return f.list_dir(f.data, a, path)
}

// spec std.fs.show: "OP PATH: MSG" (no newline; d.os is not shown).
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error {
    e := w.write_str(w.data, op_name(d.op))
    if e == ok && len(d.path) > 0 {
        e = w.write_str(w.data, " ")
        if e == ok { e = w.write_str(w.data, d.path) }
    }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

op_name :: fn(op: Op) -> string {
    switch op {
    case .open: return "open"
    case .close: return "close"
    case .read: return "read"
    case .write: return "write"
    case .size: return "size"
    case .remove: return "remove"
    case .list_dir: return "list_dir"
    }
}
pub free_list :: fn(a: *Allocator, names: []string) {
    for name in names { str.free(a, name) }
    if len(names) > 0 {
        unsafe { a.free(a.data, raw.slice_block(names)) }
    }
}
