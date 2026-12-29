// rules: std.fs.show
// kind: run
// fs.show writes "OP PATH: MSG" (no PATH when the path is empty), without
// the os number and without a newline
fmt :: import "std/fmt"
fs :: import "std/fs"
io :: import "std/io"
Gone :: error "gone away"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    _ = fs.show(w, fs.NotFound, fs.Detail.{ op = .open, path = "a/b.txt", os = 2 })
    _ = io.write_str(w, "|\n")
    _ = fs.show(w, Gone, fs.Detail.{ op = .read, os = 5 })
    _ = io.write_str(w, "|\n")
    _ = fs.show(w, fs.NotFound, fs.Detail.{ op = .list_dir, path = "dir" })
    _ = io.write_str(w, "|\n")
    _ = fs.show(w, Gone, fs.Detail.{ op = .remove, path = "x y" })
    _ = io.write_str(w, "|\n")
    // with a runtime detail
    _, err, d := fs.read_all(sys.fs, sys.alloc, "missing.txt")
    _ = fs.show(w, err, d)
    _ = io.write_str(w, "\n")
    e2 := fs.show(w, err, fs.Detail.{ op = .size })
    _ = fmt.print(w, " %\n", e2 == ok)
    return 0
}
