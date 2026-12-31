// rules: core.fs.errors core.fs.detail core.cap.optional std.fs.show
// kind: run
// the optional Fs members of the runtime: stat, mkdir and rename, their
// errors and details
fmt :: import "std/fmt"
fs :: import "std/fs"
main :: fn(sys: *System) -> int {
    f := sys.fs
    w := sys.stdout
    e1 := fs.mkdir(f, "d")
    e2, d2 := fs.mkdir(f, "d")
    e3, d3 := fs.mkdir(f, "no/d")
    _ = fmt.print(w, "mkdir: % % % % %\n", error_name(e1), error_name(e2), d2.op == .mkdir && d2.path == "d", error_name(e3), d3.path)
    b := [3]u8.{ 'a', 'b', 'c' }
    _ = fs.write_all(f, "d/x", b[..])
    fi, e4 := fs.stat(f, "d/x")
    fd, e5 := fs.stat(f, "d")
    _, e6, d6 := fs.stat(f, "d/y")
    _ = fmt.print(w, "stat: % % % % % % %\n", error_name(e4), fi.kind == .file, fi.size, error_name(e5), fd.kind == .dir, error_name(e6), d6.op == .stat)
    e7 := fs.rename(f, "d/x", "d/z")
    e8, d8 := fs.rename(f, "d/x", "d/w")
    _ = fmt.print(w, "rename: % % % %\n", error_name(e7), error_name(e8), d8.path, fs.exists(f, "d/z"))
    _ = fs.show(w, e8, d8)
    _ = fmt.print(w, "\n")
    return 0
}
