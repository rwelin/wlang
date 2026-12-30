// std/fs: files and directories (spec §18.4), through the `Fs` capability
// (`sys.fs`). The members' wrappers (`open`, `read`, …) return the
// capability's detail; `read_all` and `write_all` do a whole file at once.
//
// Errors: every function fails as spec core.fs.errors says (`NotFound`,
// `PermissionDenied`, …), with a `Detail` naming the operation and the
// path; `show` prints it.
core :: import "std/core"
raw :: import "std/raw"
str :: import "std/str"

// The file system capability (`core.Fs`).
pub Fs       :: core.Fs
// An open file.
pub File     :: core.File
// How `open` opens a file.
pub OpenMode :: core.OpenMode
// What failed and where: the operation, the path and the OS error.
pub Detail   :: core.FsDetail
// The operation of a `Detail`.
pub Op       :: core.FsOp
// The errors of spec core.fs.errors.
pub NotFound         :: core.NotFound
pub NotDirectory     :: core.NotDirectory
pub IsDirectory      :: core.IsDirectory
pub PermissionDenied :: core.PermissionDenied
pub InvalidArgument  :: core.InvalidArgument
pub OutOfMemory      :: core.OutOfMemory
pub IoFailure        :: core.IoFailure
// The error of `unsupported`'s members.
pub Unsupported      :: core.Unsupported
Writer       :: core.Writer

// Opens the file at path in the given mode.
//
// Close the file with `close`.
pub open :: fn(f: *Fs, path: string, mode: OpenMode) -> (File, Error(Detail)) {
    return f.open(f.data, path, mode)
}

// Closes file, which must not be used afterwards.
pub close :: fn(f: *Fs, file: File) -> Error(Detail) {
    return f.close(f.data, file)
}

// Reads up to len(buf) bytes of file into buf and returns their count;
// 0 at the end of the file.
pub read :: fn(f: *Fs, file: File, buf: []u8) -> (n: int, err: Error(Detail)) {
    return f.read(f.data, file, buf)
}

// Writes all of bytes to file, or fails.
pub write :: fn(f: *Fs, file: File, bytes: []u8) -> Error(Detail) {
    return f.write(f.data, file, bytes)
}

// Returns the size of file in bytes.
pub size :: fn(f: *Fs, file: File) -> (n: int, err: Error(Detail)) {
    return f.size(f.data, file)
}

// Removes the file or empty directory at path.
pub remove :: fn(f: *Fs, path: string) -> Error(Detail) {
    return f.remove(f.data, path)
}

// spec std.fs.detail: the failing step, the path argument, the step's os.
step :: fn(op: Op, path: string, d: Detail) -> Detail {
    return Detail.{ op = op, path = path, os = d.os }
}

// Returns the whole contents of the file at path, in a new allocation
// from a.
//
// Free the result with `mem.free_slice`. Errors: those of `open`, `size`
// and `read`, with `op` the step that failed (spec std.fs.detail); a
// failed allocation and a file that ends early report `.read`.
pub read_all :: fn(f: *Fs, a: *Allocator, path: string) -> ([]u8, Error(Detail)) {
    file, err, d := open(f, path, .read)
    if err != ok { return _, err, step(.open, path, d) }
    defer _ = close(f, file)
    n, err2, d2 := size(f, file)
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

// Creates or truncates the file at path and writes bytes to it.
//
// Errors: those of `open`, `write` and `close`, with `op` the step that
// failed (spec std.fs.detail).
pub write_all :: fn(f: *Fs, path: string, bytes: []u8) -> Error(Detail) {
    file, err, d := open(f, path, .write_create)
    if err != ok { return err, step(.open, path, d) }
    err, d = write(f, file, bytes)
    cerr, cd := close(f, file)
    if err != ok { return err, step(.write, path, d) }
    if cerr != ok { return cerr, step(.close, path, cd) }
    return ok
}

// Returns the names of the entries of the directory at path, in a new
// allocation from a.
//
// Free the result with `free_list`.
pub list_dir :: fn(f: *Fs, a: *Allocator, path: string) -> ([]string, Error(Detail)) {
    return f.list_dir(f.data, a, path)
}

// Writes err and its detail to w as "OP PATH: MSG", for example
// "open in.txt: not found" (spec std.fs.show).
//
// PATH and its space are left out when d.path is empty. No newline is
// written, and d.os is not shown, so the text is the same on every backend.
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

// Frees names, a result of `list_dir` from a, and every name in it.
pub free_list :: fn(a: *Allocator, names: []string) {
    for name in names { str.free(a, name) }
    if len(names) > 0 {
        unsafe { a.free(a.data, raw.slice_block(names)) }
    }
}

// Returns an Fs whose members all fail with `Unsupported`; data is its
// `data` (std.cap.unsupported).
//
// Fakes start from it and replace the members they implement.
pub unsupported :: fn(data: any) -> Fs {
    return Fs.{ data = data, open = no_open, close = no_close, read = no_read, write = no_write,
        size = no_size, remove = no_remove, list_dir = no_list_dir }
}

no_open :: fn(data: any, path: string, mode: OpenMode) -> (File, Error(Detail)) {
    return _, Unsupported, Detail.{ op = .open, path = path }
}
no_close :: fn(data: any, f: File) -> Error(Detail) { return Unsupported, Detail.{ op = .close } }
no_read :: fn(data: any, f: File, buf: []u8) -> (n: int, err: Error(Detail)) {
    return 0, Unsupported, Detail.{ op = .read }
}
no_write :: fn(data: any, f: File, bytes: []u8) -> Error(Detail) { return Unsupported, Detail.{ op = .write } }
no_size :: fn(data: any, f: File) -> (n: int, err: Error(Detail)) {
    return 0, Unsupported, Detail.{ op = .size }
}
no_remove :: fn(data: any, path: string) -> Error(Detail) {
    return Unsupported, Detail.{ op = .remove, path = path }
}
no_list_dir :: fn(data: any, a: *Allocator, path: string) -> ([]string, Error(Detail)) {
    return _, Unsupported, Detail.{ op = .list_dir, path = path }
}
