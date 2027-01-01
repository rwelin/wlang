// rules: std.fs.remove_all
// kind: run
// remove_all removes a symbolic link in the tree, not the directory or
// file it points to (t/link -> ../keep, t/d/flink -> ../../keep/file.txt)
fmt :: import "std/fmt"
fs :: import "std/fs"
main :: fn(sys: *System) -> int {
    f := sys.fs
    w := sys.stdout
    _ = fmt.print(w, "remove_all: %\n", error_name(fs.remove_all(f, sys.alloc, "t")))
    _ = fmt.print(w, "t: %\n", fs.exists(f, "t"))
    _ = fmt.print(w, "keep: % % %\n", fs.exists(f, "keep"), fs.exists(f, "keep/file.txt"), fs.exists(f, "keep/sub/y.txt"))
    return 0
}
