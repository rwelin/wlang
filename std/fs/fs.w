// std/fs: files and directories (spec §18.4), through the `Fs` capability
// (`sys.fs`). The members' wrappers (`open`, `read`, …) return the
// capability's detail; `read_all`, `write_all`, `read_text` and
// `copy_file` do a whole file at once, and `mkdir_all`, `remove_all` and
// `temp_dir` a directory tree. `stat`, `mkdir` and `rename` are optional
// members: their wrappers fail with `Unsupported` when an `Fs` has none.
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
// What a path names.
pub FileKind :: core.FileKind
// What `stat` reports.
pub FileInfo :: core.FileInfo
// A source of random bytes (`temp_dir`).
pub Random   :: core.Random
// The errors of spec core.fs.errors (and `mem.OutOfMemory`).
pub NotFound         :: core.NotFound
pub NotDirectory     :: core.NotDirectory
pub IsDirectory      :: core.IsDirectory
pub PermissionDenied :: core.PermissionDenied
pub InvalidArgument  :: core.InvalidArgument
pub IoFailure        :: core.IoFailure
pub AlreadyExists    :: core.AlreadyExists
pub InvalidUtf8      :: core.InvalidUtf8
// The error of `unsupported`'s members, and of an absent optional member.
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

// Returns what path names: its kind, size and modification time.
//
// Errors: `Unsupported` if f has no `stat`.
pub stat :: fn(f: *Fs, path: string) -> (FileInfo, Error(Detail)) {
    if m := f.stat { return m(f.data, path) }
    return _, Unsupported, Detail.{ op = .stat, path = path }
}

// Creates the directory path; its parent must exist.
//
// Errors: `AlreadyExists` if path exists; `Unsupported` if f has no `mkdir`.
pub mkdir :: fn(f: *Fs, path: string) -> Error(Detail) {
    if m := f.mkdir { return m(f.data, path) }
    return Unsupported, Detail.{ op = .mkdir, path = path }
}

// Renames from to to, replacing a file at to.
//
// The detail's path is from. Errors: `Unsupported` if f has no `rename`.
pub rename :: fn(f: *Fs, from: string, to: string) -> Error(Detail) {
    if m := f.rename { return m(f.data, from, to) }
    return Unsupported, Detail.{ op = .rename, path = from }
}

// Returns whether path names something (`stat` succeeds).
pub exists :: fn(f: *Fs, path: string) -> bool {
    _, err := stat(f, path)
    return err == ok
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

// Returns the contents of the file at path as a string, in a new
// allocation from a.
//
// Free it with `str.free`. Errors: those of `read_all`, and `InvalidUtf8`
// (op `.read`) if the contents are not UTF-8.
pub read_text :: fn(f: *Fs, a: *Allocator, path: string) -> (string, Error(Detail)) {
    b := read_all(f, a, path) else return
    s := ""
    e := ok
    unsafe { s, e = str.view_bytes(b) }
    if e != ok {
        if len(b) > 0 { unsafe { a.free(a.data, raw.slice_block(b)) } }
        return _, e, Detail.{ op = .read, path = path }
    }
    return s, ok
}

// Copies the file from to to (created or truncated), through buf.
//
// Errors: those of `open`, `read`, `write` and `close`, with the step's
// path (from for open and read, to for the rest).
pub copy_file :: fn(f: *Fs, from: string, to: string, buf: []u8) -> Error(Detail)
    requires len(buf) > 0
{
    src, err, d := open(f, from, .read)
    if err != ok { return err, step(.open, from, d) }
    defer _ = close(f, src)
    dst, err2, d2 := open(f, to, .write_create)
    if err2 != ok { return err2, step(.open, to, d2) }
    while true {
        n, e, d3 := read(f, src, buf)
        if e != ok {
            _ = close(f, dst)
            return e, step(.read, from, d3)
        }
        if n == 0 { break }
        e, d3 = write(f, dst, buf[..n])
        if e != ok {
            _ = close(f, dst)
            return e, step(.write, to, d3)
        }
    }
    e, d4 := close(f, dst)
    if e != ok { return e, step(.close, to, d4) }
    return ok
}

// Creates the directory path and every missing directory above it;
// nothing if it exists already.
//
// Errors: those of `mkdir`, and `NotDirectory` (op `.mkdir`) if path or a
// directory above it names something else.
pub mkdir_all :: fn(f: *Fs, path: string) -> Error(Detail) {
    for i in 1..len(path) + 1 {
        // each prefix that ends before a '/' (or at the end), but not in a run of them
        if i < len(path) && path[i] != '/' || path[i - 1] == '/' { continue }
        p := path[..i]
        err, d := mkdir(f, p)
        if err == AlreadyExists {
            fi, e2 := stat(f, p)
            if e2 == ok && fi.kind != .dir { return NotDirectory, Detail.{ op = .mkdir, path = p } }
        } else if err != ok {
            return err, d
        }
    }
    return ok
}

// Removes path: a file, a symbolic link (not what it points to), or a
// directory and everything in it. A path that does not exist is not an
// error.
//
// It calls `remove` first, and lists path only when that fails with an
// error other than `PermissionDenied` and `stat` reports a directory
// (spec std.fs.remove_all): `remove` unlinks a link without following it,
// `stat` follows it. a holds the names and paths it lists while it works,
// freed before it returns. Errors: those of `remove`, `stat` and
// `list_dir`, for the path that failed (a view into a's memory is not
// kept: the detail's path is path when a nested one fails).
pub remove_all :: fn(f: *Fs, a: *Allocator, path: string) -> Error(Detail) {
    err, d := remove(f, path)
    if err == ok || err == NotFound { return ok }
    if err == PermissionDenied { return err, d }
    fi, e1 := stat(f, path)
    if e1 != ok || fi.kind != .dir { return err, d }
    names := list_dir(f, a, path) else return
    defer free_list(a, names)
    for name in names {
        b := str.builder(a)
        e3 := str.append(&b, path)
        if e3 == ok { e3 = str.append(&b, "/") }
        if e3 == ok { e3 = str.append(&b, name) }
        if e3 != ok {
            str.builder_release(&b)
            return e3, Detail.{ op = .remove, path = path }
        }
        sub := str.finish(&b)
        e4, d4 := remove_all(f, a, sub)
        str.free(a, sub)
        if e4 != ok { return e4, Detail.{ op = d4.op, path = path, os = d4.os } }
    }
    return remove(f, path)
}

// Creates a new, empty directory in parent with a random name
// (`w-` and 16 hexadecimal digits from r) and returns its path, in a new
// allocation from a.
//
// Free the path with `str.free`; remove the directory with `remove_all`.
// Errors: those of `mkdir`, and of r (op `.mkdir`, path parent).
pub temp_dir :: fn(f: *Fs, r: *Random, a: *Allocator, parent: string) -> (string, Error(Detail)) {
    for attempt in 0..100 {
        rb: [8]u8
        e := r.fill(r.data, rb[..])
        if e != ok { return _, e, Detail.{ op = .mkdir, path = parent } }
        b := str.builder(a)
        e = str.append(&b, parent)
        if e == ok && len(parent) > 0 && parent[len(parent) - 1] != '/' { e = str.append(&b, "/") }
        if e == ok { e = str.append(&b, "w-") }
        for x in rb {
            hi := cast(int, x >> 4)
            lo := cast(int, x & 15)
            if e == ok { e = str.append(&b, HEX[hi..hi + 1]) }
            if e == ok { e = str.append(&b, HEX[lo..lo + 1]) }
        }
        if e != ok {
            str.builder_release(&b)
            return _, e, Detail.{ op = .mkdir, path = parent }
        }
        p := str.finish(&b)
        err, d := mkdir(f, p)
        if err == ok { return p, ok }
        str.free(a, p)
        if err != AlreadyExists { return _, err, Detail.{ op = .mkdir, path = parent, os = d.os } }
    }
    return _, AlreadyExists, Detail.{ op = .mkdir, path = parent }
}

HEX :: "0123456789abcdef"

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
    case .stat: return "stat"
    case .mkdir: return "mkdir"
    case .rename: return "rename"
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
