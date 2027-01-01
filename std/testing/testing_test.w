// The tests of std/testing's capability fakes (std/STYLE.md §12).

test "mem_files: the errors of core.fs.errors" (sys: *System) {
    m := mem_files(sys.alloc)
    defer mem_files_release(&m)
    f := mem_files_fs(&m)
    e0 := mem_files_add(&m, "file", "abc")
    e1 := mf_mkdir(f.data, "dir")
    assert(e0 == ok && e1 == ok)
    _, a, d := f.open(f.data, "missing", .read)
    assert(a == core.NotFound && d.op == .open && d.path == "missing")
    _, b, _ := f.open(f.data, "missing/x", .write_create)
    _, c, _ := f.open(f.data, "dir", .append)
    _, e, _ := f.open(f.data, "file/x", .write_create)
    _, g, _ := f.open(f.data, "a\x00b", .read)
    assert(b == core.NotFound && c == core.IsDirectory && e == core.NotDirectory && g == core.InvalidArgument)
    _, h, _ := f.list_dir(f.data, sys.alloc, "file")
    _, i, _ := f.list_dir(f.data, sys.alloc, "missing")
    r1 := f.remove(f.data, "missing")
    r2 := f.close(f.data, File.{ handle = 99 })
    assert(h == core.NotDirectory && i == core.NotFound && r1 == core.NotFound && r2 == core.InvalidArgument)
}

test "mem_files: files, appending, listing" (sys: *System) {
    m := mem_files(sys.alloc)
    defer mem_files_release(&m)
    f := mem_files_fs(&m)
    m.now = 77
    e0 := mf_mkdir(f.data, "d")
    e1 := mem_files_add(&m, "d/b", "12")
    e2 := mem_files_add(&m, "d/a", "")
    assert(e0 == ok && e1 == ok && e2 == ok)
    w, e3 := f.open(f.data, "d/b", .append)
    more := [2]u8.{ '3', '4' }
    e4 := f.write(f.data, w, more[..])
    n, e5 := f.size(f.data, w)
    e6 := f.close(f.data, w)
    assert(e3 == ok && e4 == ok && e5 == ok && n == 4 && e6 == ok)
    r, _ := f.open(f.data, "d/b", .read)
    buf: [8]u8
    k, e7 := f.read(f.data, r, buf[..])
    k2, _ := f.read(f.data, r, buf[..])
    _ = f.close(f.data, r)
    assert(e7 == ok && k == 4 && buf[3] == '4' && k2 == 0)
    names, e8 := f.list_dir(f.data, sys.alloc, "d")
    assert(e8 == ok && len(names) == 2 && names[0] == "a" && names[1] == "b")
    for s in names { str.free(sys.alloc, s) }
    if len(names) > 0 { list_free(sys.alloc, names) }
    top, _ := f.list_dir(f.data, sys.alloc, ".")
    assert(len(top) == 1 && top[0] == "d")
    for s in top { str.free(sys.alloc, s) }
    list_free(sys.alloc, top)
    if st := f.stat {
        fi, _ := st(f.data, "d/b")
        assert(fi.size == 4 && fi.mtime_ns == 77)
    }
}

test "mem_files: list_dir frees what it made when an allocation fails" (sys: *System) {
    m := mem_files(sys.alloc)
    defer mem_files_release(&m)
    f := mem_files_fs(&m)
    e0 := mf_mkdir(f.data, "d")
    e1 := mem_files_add(&m, "d/a", "")
    e2 := mem_files_add(&m, "d/b", "")
    e3 := mem_files_add(&m, "d/c", "")
    assert(e0 == ok && e1 == ok && e2 == ok && e3 == ok)
    // an OOM sweep: each failure leaks nothing (the test's allocator checks)
    for n in 0..20 {
        fl := failing(sys.alloc, n)
        fa := failing_allocator(&fl)
        names, err := f.list_dir(f.data, &fa, "d")
        if err != ok {
            assert(err == core.OutOfMemory)
            continue
        }
        assert(len(names) == 3)
        for s in names { str.free(&fa, s) }
        list_free(&fa, names)
        break
    }
}

list_free :: fn(a: *Allocator, names: []string) {
    unsafe { a.free(a.data, raw.slice_block(names)) }
}

test "mem_files: rename moves a directory's entries" (sys: *System) {
    m := mem_files(sys.alloc)
    defer mem_files_release(&m)
    f := mem_files_fs(&m)
    _ = mf_mkdir(f.data, "x")
    _ = mem_files_add(&m, "x/f", "1")
    _ = mem_files_add(&m, "g", "2")
    if rn := f.rename {
        e1 := rn(f.data, "x", "y")
        e2 := rn(f.data, "g", "y/f")
        e3 := rn(f.data, "y", "y/z")
        assert(e1 == ok && e2 == ok && e3 == core.InvalidArgument)
    }
    _, a, _ := f.open(f.data, "x/f", .read)
    r, b, _ := f.open(f.data, "y/f", .read)
    buf: [4]u8
    n, _ := f.read(f.data, r, buf[..])
    _ = f.close(f.data, r)
    assert(a == core.NotFound && b == ok && n == 1 && buf[0] == '2')
}

test "fake_clock" {
    fc := FakeClock.{ mono = 10, wall = 20 }
    c := fake_clock(&fc)
    a := c.monotonic(c.data)
    b := c.wall(c.data)
    if s := c.sleep { s(c.data, 5) }
    assert(a == 10 && b == 20 && fc.mono == 15 && fc.wall == 25 && fc.slept == 5)
}
