// rules: std.fs.helpers std.fs.remove_all core.fs.errors core.fs.detail core.fs.list_dir
// kind: run
// the Fs members and fs helpers in a temporary directory
fs :: import "std/fs"
fmt :: import "std/fmt"
str :: import "std/str"

main :: fn(sys: *System) -> int {
    f := sys.fs
    w := sys.stdout
    dir, err, d := fs.temp_dir(f, sys.random, sys.alloc, ".")
    if err != ok {
        _ = fs.show(sys.stderr, err, d)
        return 1
    }
    defer str.free(sys.alloc, dir)
    a := sys.alloc
    sub := p(a, dir, "a/b/c")
    file := p(a, dir, "a/f.txt")
    moved := p(a, dir, "a/b/g.txt")
    copy := p(a, dir, "copy.txt")
    defer str.free(a, sub)
    defer str.free(a, file)
    defer str.free(a, moved)
    defer str.free(a, copy)
    _ = fmt.print(w, "mkdir_all: %\n", error_name(fs.mkdir_all(f, sub)))
    fi, e1 := fs.stat(f, sub)
    _ = fmt.print(w, "stat dir: % %\n", error_name(e1), fi.kind == .dir)
    e2, d2 := fs.mkdir(f, sub)
    _ = fmt.print(w, "mkdir again: % %\n", error_name(e2), d2.op == .mkdir)
    msg := [5]u8.{ 'h', 'e', 'l', 'l', 'o' }
    _ = fmt.print(w, "write_all: %\n", error_name(fs.write_all(f, file, msg[..])))
    fi, e1 = fs.stat(f, file)
    _ = fmt.print(w, "stat file: % % % %\n", error_name(e1), fi.kind == .file, fi.size, fi.mtime_ns > 0)
    _ = fmt.print(w, "rename: %\n", error_name(fs.rename(f, file, moved)))
    _ = fmt.print(w, "exists: % %\n", fs.exists(f, file), fs.exists(f, moved))
    buf: [2]u8
    _ = fmt.print(w, "copy_file: %\n", error_name(fs.copy_file(f, moved, copy, buf[..])))
    text, e3 := fs.read_text(f, a, copy)
    _ = fmt.print(w, "read_text: % %\n", error_name(e3), text)
    str.free(a, text)
    _, e4, d4 := fs.stat(f, file)
    _ = fmt.print(w, "stat missing: % %\n", error_name(e4), d4.op == .stat)
    e5, _ := fs.rename(f, file, copy)
    _ = fmt.print(w, "rename missing: %\n", error_name(e5))
    nosuch := p(a, dir, "no/such")
    defer str.free(a, nosuch)
    e6, _ := fs.mkdir(f, nosuch)
    _ = fmt.print(w, "mkdir no parent: %\n", error_name(e6))
    names, _ := fs.list_dir(f, a, dir)
    _ = fmt.print(w, "list: % % %\n", len(names), names[0], names[1])
    fs.free_list(a, names)
    _ = fmt.print(w, "remove_all: %\n", error_name(fs.remove_all(f, a, dir)))
    _ = fmt.print(w, "gone: %\n", !fs.exists(f, dir))
    return 0
}

// dir/name in a new allocation from a.
p :: fn(a: *Allocator, dir: string, name: string) -> string {
    b := str.builder(a)
    _ = str.append(&b, dir)
    _ = str.append(&b, "/")
    _ = str.append(&b, name)
    return str.finish(&b)
}
