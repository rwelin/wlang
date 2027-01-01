fs  :: import "std/fs"
mem :: import "std/mem"

// The number of lines of a file. It reads files through f and nothing else.
count_lines :: fn(f: *fs.Fs, a: *Allocator, path: string) -> (int, Error(fs.Detail)) {
    data, err, d := fs.read_all(f, a, path)
    if err != ok {
        return _, err, d
    }
    defer mem.free_slice(a, data)
    n := 0
    for b in data {
        if b == '\n' { n += 1 }
    }
    return n, ok
}

// A file system with one file, "notes.txt", whose contents are text.
OneFile :: struct {
    text: string
    pos:  int
}

one_open :: fn(data: any, path: string, mode: fs.OpenMode) -> (fs.File, Error(fs.Detail)) {
    if path != "notes.txt" {
        return _, fs.NotFound, .{ op = .open, path = path }
    }
    from_any(OneFile, data).pos = 0
    return .{ handle = 1 }, ok
}

one_size :: fn(data: any, file: fs.File) -> (int, Error(fs.Detail)) {
    return len(from_any(OneFile, data).text), ok
}

one_read :: fn(data: any, file: fs.File, buf: []u8) -> (int, Error(fs.Detail)) {
    s := from_any(OneFile, data)
    n := min(len(buf), len(s.text) - s.pos)
    for i in 0..n {
        buf[i] = s.text[s.pos + i]
    }
    s.pos += n
    return n, ok
}

fake_fs :: fn(state: *OneFile) -> fs.Fs {
    f := fs.unsupported(to_any(state))     // every member fails with Unsupported
    f.open = one_open
    f.size = one_size
    f.read = one_read
    return f
}

test "counts the lines of a file" (sys: *System) {
    state := OneFile.{ text = "one\ntwo\nthree\n" }
    f := fake_fs(&state)
    n, err := count_lines(&f, sys.alloc, "notes.txt")
    assert(err == ok)
    assert(n == 3, "got % lines", n)
}

test "a missing file is NotFound, with the path" (sys: *System) {
    state := OneFile.{ text = "" }
    f := fake_fs(&state)
    _, err, d := count_lines(&f, sys.alloc, "other.txt")
    assert(err == fs.NotFound)
    assert(d.op == .open && d.path == "other.txt")
}
