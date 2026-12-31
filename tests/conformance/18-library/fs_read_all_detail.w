// rules: std.fs.detail err.detail.forward
// kind: run
// fs.read_all and fs.write_all report the step that failed, their path
// argument and the step's os; fs.open forwards the capability's detail
fmt :: import "std/fmt"
fs :: import "std/fs"
Fake :: struct { fail: fs.Op; short: bool }
f_open :: fn(data: any, path: string, mode: fs.OpenMode) -> (fs.File, Error(fs.Detail)) {
    f := from_any(Fake, data)
    if f.fail == .open { return _, fs.NotFound, fs.Detail.{ op = .open, path = path, os = 2 } }
    return fs.File.{ handle = 1 }, ok
}
f_close :: fn(data: any, file: fs.File) -> Error(fs.Detail) {
    f := from_any(Fake, data)
    if f.fail == .close { return IoFailure, fs.Detail.{ op = .close, os = 5 } }
    return ok
}
f_read :: fn(data: any, file: fs.File, buf: []u8) -> (n: int, err: Error(fs.Detail)) {
    f := from_any(Fake, data)
    if f.fail == .read { return 0, IoFailure, fs.Detail.{ op = .read, os = 4 } }
    if f.short { return 0, ok }
    for i in 0..len(buf) { buf[i] = 'x' }
    return len(buf), ok
}
f_write :: fn(data: any, file: fs.File, bytes: []u8) -> Error(fs.Detail) {
    f := from_any(Fake, data)
    if f.fail == .write { return IoFailure, fs.Detail.{ op = .write, os = 28 } }
    return ok
}
f_size :: fn(data: any, file: fs.File) -> (n: int, err: Error(fs.Detail)) {
    f := from_any(Fake, data)
    if f.fail == .size { return 0, IoFailure, fs.Detail.{ op = .size, os = 9 } }
    return 3, ok
}
f_remove :: fn(data: any, path: string) -> Error(fs.Detail) { return ok }
f_list :: fn(data: any, a: *Allocator, path: string) -> ([]string, Error(fs.Detail)) {
    return _, NotDirectory, fs.Detail.{ op = .list_dir, path = path, os = 20 }
}
IoFailure :: error "input/output failure"
NotDirectory :: error "not a directory"
op_name :: fn(op: fs.Op) -> string {
    switch op {
    case .open: return "open"
    case .close: return "close"
    case .read: return "read"
    case .write: return "write"
    case .size: return "size"
    case .remove: return "remove"
    case .list_dir: return "list_dir"
    else: return "other"
    }
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    k := Fake.{ fail = .remove }
    v := fs.Fs.{ data = to_any(&k), open = f_open, close = f_close, read = f_read, write = f_write,
                 size = f_size, remove = f_remove, list_dir = f_list }
    for op in [4]fs.Op.{ .open, .size, .read, .remove } {
        k.fail = op
        data, err, d := fs.read_all(&v, sys.alloc, "in.txt")
        _ = fmt.print(w, "read_all %: % % % %\n", op_name(op), error_message(err), op_name(d.op), d.path, d.os)
        _ = data
    }
    k.fail = .remove
    k.short = true
    _, err, d := fs.read_all(&v, sys.alloc, "short.txt")
    _ = fmt.print(w, "short: % % % %\n", error_message(err), op_name(d.op), d.path, d.os)
    k.short = false
    bytes := [2]u8.{ 'h', 'i' }
    for op in [4]fs.Op.{ .open, .write, .close, .remove } {
        k.fail = op
        err, d = fs.write_all(&v, "out.txt", bytes[..])
        _ = fmt.print(w, "write_all %: % % % %\n", op_name(op), error_message(err), op_name(d.op), d.path, d.os)
    }
    k.fail = .open
    _, err, d = fs.open(&v, "direct.txt", .read)
    _ = fmt.print(w, "open: % % %\n", op_name(d.op), d.path, d.os)
    _, err, d = fs.list_dir(&v, sys.alloc, "dir")
    _ = fmt.print(w, "list_dir: % % %\n", op_name(d.op), d.path, d.os)
    return 0
}
