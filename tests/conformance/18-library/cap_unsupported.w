// rules: std.cap.unsupported std.core.api
// kind: run
// The unsupported capabilities: every member fails with Unsupported or
// returns an empty result, and a fake replaces only what it implements.
fmt :: import "std/fmt"
fs :: import "std/fs"
io :: import "std/io"
time :: import "std/time"
proc :: import "std/proc"

Files :: struct { opened: int }

fake_open :: fn(data: any, path: string, mode: fs.OpenMode) -> (fs.File, Error(fs.Detail)) {
    f := from_any(Files, data)
    f.opened += 1
    return fs.File.{ handle = 7 }, ok
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    files := Files.{}
    u := fs.unsupported(to_any(&files))
    _, err, d := fs.open(&u, "a.txt", .read)
    _ = fs.show(w, err, d)
    _ = io.write_str(w, "\n")
    buf: [4]u8
    n, err2, d2 := fs.read(&u, fs.File.{}, buf[..])
    _ = fmt.print(w, "% % ", n, err2)
    _ = fs.show(w, err2, d2)
    _ = io.write_str(w, "\n")
    _, err3, d3 := fs.list_dir(&u, sys.alloc, "dir")
    _ = fs.show(w, err3, d3)
    _ = io.write_str(w, "\n")
    err4, d4 := fs.remove(&u, "gone")
    _ = fs.show(w, err4, d4)
    _ = io.write_str(w, "\n")
    err5 := fs.close(&u, fs.File.{})
    _ = fmt.print(w, "close: %\n", err5 == fs.Unsupported)

    // a fake that implements only open
    u.open = fake_open
    file, err6 := fs.open(&u, "b.txt", .read)
    _ = fmt.print(w, "fake: % % %\n", err6, file.handle, files.opened)
    _, err7 := fs.size(&u, file)
    _ = fmt.print(w, "size: %\n", err7)

    r := io.unsupported_reader(to_any(&files))
    k, rerr := io.read(&r, buf[..])
    wr := io.unsupported_writer(to_any(&files))
    _ = fmt.print(w, "% % % %\n", k, rerr, io.write_str(&wr, "x"), io.write(&wr, buf[..]))

    c := time.unsupported(to_any(&files))
    _ = fmt.print(w, "% %\n", time.monotonic_ns(&c), time.wall_ns(&c))
    p := proc.unsupported(to_any(&files))
    _ = fmt.print(w, "%\n", proc.env(&p, "HOME") == none)
    return 0
}
