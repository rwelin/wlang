// The examples of std/fs, shown in its reference (std/STYLE.md §11).
fs :: import "std/fs"
fmt :: import "std/fmt"

test "example: fs.list_dir" (sys: *System) {
    names, err := fs.list_dir(sys.fs, sys.alloc, ".")
    assert(err == ok)
    defer fs.free_list(sys.alloc, names)
    for name in names { assert(len(name) > 0) }
}

test "example: fs.show" (sys: *System) {
    _, err, d := fs.read_all(sys.fs, sys.alloc, "no/such/file.txt")
    assert(err == fs.NotFound && d.op == .open)
    _ = fs.show(sys.stderr, err, d)     // open no/such/file.txt: not found
}

// A fake file system with one file, built from fs.unsupported.
Fake :: struct { opens: int }

fake_open :: fn(data: any, path: string, mode: fs.OpenMode) -> (fs.File, Error(fs.Detail)) {
    if path != "a.txt" { return _, fs.NotFound, fs.Detail.{ op = .open, path = path } }
    from_any(Fake, data).opens += 1
    return fs.File.{ handle = 1 }, ok
}

test "example: fs.unsupported" (sys: *System) {
    state := Fake.{}
    f := fs.unsupported(to_any(&state))
    f.open = fake_open
    file, err := fs.open(&f, "a.txt", .read)
    assert(err == ok && state.opens == 1)
    _, err2 := fs.size(&f, file)
    assert(err2 == fs.Unsupported)
}
