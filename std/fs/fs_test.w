// The tests of std/fs (std/STYLE.md §12), on testing.mem_files_fs.
testing :: import "std/testing"
random :: import "std/random"

test "stat, mkdir, rename and exists" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    f := testing.fs(&m)
    err, d := mkdir(&f, "d")
    assert(err == ok)
    x1 := exists(&f, "d")
    x2 := exists(&f, "d/x")
    assert(x1 && !x2)
    err, d = mkdir(&f, "d")
    assert(err == AlreadyExists && d.op == .mkdir && d.path == "d")
    err, d = mkdir(&f, "no/x")
    assert(err == NotFound)
    err = testing.mem_files_add(&m, "d/a.txt", "hello")
    assert(err == ok)
    fi, e2 := stat(&f, "d/a.txt")
    assert(e2 == ok && fi.kind == .file && fi.size == 5)
    fi, e2 = stat(&f, "d")
    assert(e2 == ok && fi.kind == .dir)
    err, d = rename(&f, "d/a.txt", "d/b.txt")
    x1 = exists(&f, "d/a.txt")
    x2 = exists(&f, "d/b.txt")
    assert(err == ok && !x1 && x2)
    err, d = rename(&f, "d/zz", "d/y")
    assert(err == NotFound && d.op == .rename && d.path == "d/zz")
}

test "optional members that are absent" {
    n := 0
    f := unsupported(to_any(&n))
    _, e1, d1 := stat(&f, "x")
    assert(e1 == Unsupported && d1.op == .stat && d1.path == "x")
    e2 := mkdir(&f, "x")
    e3 := rename(&f, "x", "y")
    x := exists(&f, "x")
    assert(e2 == Unsupported && e3 == Unsupported && !x)
}

test "read_text and copy_file" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    f := testing.fs(&m)
    e0 := testing.mem_files_add(&m, "a", "some text")
    buf: [3]u8
    e1 := copy_file(&f, "a", "b", buf[..])
    assert(e0 == ok && e1 == ok)
    s, err := read_text(&f, sys.alloc, "b")
    assert(err == ok && s == "some text")
    str.free(sys.alloc, s)
    e2, d2 := copy_file(&f, "none", "c", buf[..])
    assert(e2 == NotFound && d2.op == .open && d2.path == "none")
    bad := [2]u8.{ 0xFF, 0xFE }
    e4 := write_all(&f, "bad", bad[..])
    assert(e4 == ok)
    _, e3, d3 := read_text(&f, sys.alloc, "bad")
    assert(e3 == InvalidUtf8 && d3.op == .read)
}

test "mkdir_all and remove_all" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    f := testing.fs(&m)
    e1 := mkdir_all(&f, "a/b/c")
    e2 := mkdir_all(&f, "a/b/c")
    e3 := mkdir_all(&f, "a/b/")
    assert(e1 == ok && e2 == ok && e3 == ok)
    fi, _ := stat(&f, "a/b/c")
    assert(fi.kind == .dir)
    e1 = testing.mem_files_add(&m, "a/b/f", "x")
    e2 = testing.mem_files_add(&m, "a/g", "y")
    assert(e1 == ok && e2 == ok)
    err, d := mkdir_all(&f, "a/b/f/h")
    assert(err == NotDirectory && d.path == "a/b/f")
    e4, _ := remove(&f, "a")
    assert(e4 == IoFailure)
    e5 := remove_all(&f, sys.alloc, "a")
    x1 := exists(&f, "a")
    x2 := exists(&f, "a/b/f")
    e6 := remove_all(&f, sys.alloc, "a")
    assert(e5 == ok && !x1 && !x2 && e6 == ok)
}

test "temp_dir" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    f := testing.fs(&m)
    g := random.gen(1)
    r := random.gen_random(&g)
    e0 := mkdir(&f, "tmp")
    p, err := temp_dir(&f, &r, sys.alloc, "tmp")
    x := exists(&f, p)
    assert(e0 == ok && err == ok && len(p) == 22 && str.starts_with(p, "tmp/w-") && x)
    // the same sequence again: the first name exists, the next one is new
    g = random.gen(1)
    q, err2 := temp_dir(&f, &r, sys.alloc, "tmp/")
    assert(err2 == ok && q != p && len(q) == 22)
    str.free(sys.alloc, p)
    str.free(sys.alloc, q)
    _, e3, d3 := temp_dir(&f, &r, sys.alloc, "none")
    assert(e3 == NotFound && d3.op == .mkdir && d3.path == "none")
    n := 0
    u := random.unsupported(to_any(&n))
    _, e4, _ := temp_dir(&f, &u, sys.alloc, "tmp")
    assert(e4 == random.Unsupported)
}

test "show names the new operations" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    f := testing.fs(&m)
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    _, e1, d1 := stat(&f, "x")
    e2, d2 := rename(&f, "x", "y")
    e3 := show(&w, e1, d1)
    e4 := show(&w, e2, d2)
    assert(e3 == ok && e4 == ok)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "stat x: not foundrename x: not found")
}

test "list_dir on the real file system frees what it made when an allocation fails" (sys: *System) {
    a := sys.alloc
    dir, err := temp_dir(sys.fs, sys.random, a, ".")
    if err == Unsupported { return }     // a C build without POSIX (W_NO_POSIX)
    assert(err == ok)
    defer str.free(a, dir)
    for name in [3]string.{ "/a", "/b", "/c" } {
        b := str.builder(a)
        _ = str.append(&b, dir)
        _ = str.append(&b, name)
        p := str.finish(&b)
        e := write_all(sys.fs, p, []u8.{})
        str.free(a, p)
        assert(e == ok)
    }
    // an OOM sweep: each failure leaks nothing (the test's allocator checks)
    for n in 0..20 {
        fl := testing.failing(a, n)
        fa := testing.allocator(&fl)
        names, e := list_dir(sys.fs, &fa, dir)
        if e != ok {
            assert(e == core.OutOfMemory)
            continue
        }
        assert(len(names) == 3)
        free_list(&fa, names)
        break
    }
    e2 := remove_all(sys.fs, a, dir)
    assert(e2 == ok)
}
