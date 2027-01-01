// rules: std.fs.helpers std.fs.remove_all
// kind: run
// the whole-file and directory-tree helpers of std/fs
fmt :: import "std/fmt"
fs :: import "std/fs"
str :: import "std/str"
main :: fn(sys: *System) -> int {
    f := sys.fs
    w := sys.stdout
    a := sys.alloc
    _ = fmt.print(w, "mkdir_all: % %\n", error_name(fs.mkdir_all(f, "t/a/b")), error_name(fs.mkdir_all(f, "t/a/b/")))
    b := [2]u8.{ 'h', 'i' }
    _ = fs.write_all(f, "t/a/file", b[..])
    e1, d1 := fs.mkdir_all(f, "t/a/file/c")
    _ = fmt.print(w, "not a directory: % %\n", error_name(e1), d1.path)
    buf: [1]u8
    _ = fmt.print(w, "copy_file: %\n", error_name(fs.copy_file(f, "t/a/file", "t/copy", buf[..])))
    s, e2 := fs.read_text(f, a, "t/copy")
    _ = fmt.print(w, "read_text: % %\n", error_name(e2), s)
    str.free(a, s)
    bad := [1]u8.{ 0xC0 }
    _ = fs.write_all(f, "t/bad", bad[..])
    _, e3, d3 := fs.read_text(f, a, "t/bad")
    _ = fmt.print(w, "invalid: % %\n", error_name(e3), d3.op == .read)
    p, e4 := fs.temp_dir(f, sys.random, a, "t")
    _ = fmt.print(w, "temp_dir: % % % %\n", error_name(e4), len(p), str.starts_with(p, "t/w-"), fs.exists(f, p))
    str.free(a, p)
    _ = fmt.print(w, "remove_all: % % %\n", error_name(fs.remove_all(f, a, "t")), fs.exists(f, "t"), error_name(fs.remove_all(f, a, "t")))
    return 0
}
