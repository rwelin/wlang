// rules: core.fs.modes
// kind: run
// write_create and write_executable create or truncate, append writes at
// the end, read reads
fmt :: import "std/fmt"
fs :: import "std/fs"
str :: import "std/str"
put :: fn(f: *fs.Fs, path: string, m: fs.OpenMode, s: string) -> Error {
    file, err := fs.open(f, path, m)
    if err != ok { return err }
    b := [3]u8.{ s[0], s[1], s[2] }
    err = fs.write(f, file, b[..])
    if err != ok { return err }
    return fs.close(f, file)
}
show :: fn(sys: *System, path: string) {
    b, err := fs.read_all(sys.fs, sys.alloc, path)
    if err != ok {
        _ = fmt.print(sys.stdout, "read failed\n")
        return
    }
    s, e := str.from_bytes(sys.alloc, b)
    if e == ok {
        _ = fmt.print(sys.stdout, "%\n", s)
        str.free(sys.alloc, s)
    }
    sl := b
    if len(sl) > 0 { unsafe { sys.alloc.free(sys.alloc.data, raw.slice_block(sl)) } }
}
raw :: import "std/raw"
main :: fn(sys: *System) -> int {
    f := sys.fs
    if put(f, "a.out", .write_executable, "abc") != ok { return 1 }
    show(sys, "a.out")
    if put(f, "a.out", .append, "def") != ok { return 1 }
    show(sys, "a.out")
    if put(f, "a.out", .write_executable, "ghi") != ok { return 1 }
    show(sys, "a.out")
    if put(f, "a.out", .write_create, "jkl") != ok { return 1 }
    if put(f, "a.out", .append, "mno") != ok { return 1 }
    show(sys, "a.out")
    if put(f, "b.out", .append, "pqr") != ok { return 1 }
    show(sys, "b.out")
    _ = f.remove(f.data, "a.out")
    _ = f.remove(f.data, "b.out")
    return 0
}
