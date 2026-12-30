// rules: core.fs.errors
// kind: run
// the core error of each failing Fs member is the same in every
// implementation: missing paths are NotFound in every mode
fmt :: import "std/fmt"
fs :: import "std/fs"
core :: import "std/core"
main :: fn(sys: *System) -> int {
    f := sys.fs
    w := sys.stdout
    modes := [4]fs.OpenMode.{ .read, .write_create, .append, .write_executable }
    _, e0 := fs.open(f, "missing.txt", .read)
    _ = fmt.print(w, "open missing: %\n", name(e0))
    for m, i in modes {
        _, e2 := fs.open(f, "missing_dir/x.txt", m)
        _, e3 := fs.open(f, "dir", m)
        _, e4 := fs.open(f, "file.txt/x.txt", m)
        _, e5 := fs.open(f, "a\x00b", m)
        _ = fmt.print(w, "open mode %: % % % %\n", i, name(e2), name(e3), name(e4), name(e5))
    }
    _ = fmt.print(w, "remove: % % %\n", name(f.remove(f.data, "missing.txt")), name(f.remove(f.data, "missing_dir/x.txt")),
        name(f.remove(f.data, "file.txt/x.txt")))
    _, e1 := fs.list_dir(f, sys.alloc, "missing")
    _, e2 := fs.list_dir(f, sys.alloc, "file.txt")
    _, e3 := fs.list_dir(f, sys.alloc, "file.txt/x")
    _ = fmt.print(w, "list_dir: % % %\n", name(e1), name(e2), name(e3))
    bad := fs.File.{ handle = 12345 }
    buf: [4]u8
    _, r := fs.read(f, bad, buf[..])
    _, s := f.size(f.data, bad)
    _ = fmt.print(w, "handle: % % % %\n", name(fs.close(f, bad)), name(r), name(fs.write(f, bad, buf[..])), name(s))
    // a closed handle
    file, err := fs.open(f, "file.txt", .read)
    if err != ok { return 1 }
    if fs.close(f, file) != ok { return 1 }
    _ = fmt.print(w, "closed: %\n", name(fs.close(f, file)))
    return 0
}
name :: fn(e: Error) -> string {
    switch e {
    case ok: return "ok"
    case core.NotFound: return "NotFound"
    case core.NotDirectory: return "NotDirectory"
    case core.IsDirectory: return "IsDirectory"
    case core.PermissionDenied: return "PermissionDenied"
    case core.InvalidArgument: return "InvalidArgument"
    case core.OutOfMemory: return "OutOfMemory"
    case core.IoFailure: return "IoFailure"
    else: return "other"
    }
}
