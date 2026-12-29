// rules: core.fs.detail err.detail.bind
// kind: run
// the runtime's Fs fills the detail of a failed member: op and, for the
// path-based members, the path argument; handle-based members leave the
// path empty
fmt :: import "std/fmt"
fs :: import "std/fs"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    _, err, d := sys.fs.open(sys.fs.data, "no_such_file.txt", .read)
    _ = fmt.print(w, "% % %\n", err == fs.NotFound, d.op == .open, d.path)
    err, d = sys.fs.remove(sys.fs.data, "no_such_file.txt")
    _ = fmt.print(w, "% % %\n", err != ok, d.op == .remove, d.path)
    _, err, d = sys.fs.list_dir(sys.fs.data, sys.alloc, "no_such_dir")
    _ = fmt.print(w, "% % %\n", err == fs.NotFound, d.op == .list_dir, d.path)
    bad := fs.File.{ handle = 12345 }
    err, d = sys.fs.close(sys.fs.data, bad)
    _ = fmt.print(w, "% % [%]\n", err != ok, d.op == .close, d.path)
    _, err, d = sys.fs.size(sys.fs.data, bad)
    _ = fmt.print(w, "% % [%]\n", err != ok, d.op == .size, d.path)
    buf: [4]u8
    _, err, d = sys.fs.read(sys.fs.data, bad, buf[..])
    _ = fmt.print(w, "% % [%]\n", err != ok, d.op == .read, d.path)
    err, d = sys.fs.write(sys.fs.data, bad, buf[..])
    _ = fmt.print(w, "% % [%]\n", err != ok, d.op == .write, d.path)
    // success: the detail is zero
    _, err, d = sys.fs.list_dir(sys.fs.data, sys.alloc, ".")
    _ = fmt.print(w, "% % [%] %\n", err == ok, d.op == .open, d.path, d.os)
    return 0
}
