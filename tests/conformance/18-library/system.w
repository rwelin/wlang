// rules: core.system.def core.system.args std.core.api entry.sys.valid
// kind: run
// args: alpha beta
fmt :: import "std/fmt"
fs :: import "std/fs"
proc :: import "std/proc"
time :: import "std/time"
io :: import "std/io"
str :: import "std/str"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    _ = fmt.print(w, "% args:", len(sys.args))
    for a, i in sys.args {
        if i > 0 { _ = fmt.print(w, " %", a) }
    }
    _ = fmt.print(w, "\n")
    path := "system_test.tmp"
    bytes, err := str.to_bytes(sys.alloc, "line one\nline two\n")
    if err != ok { return 1 }
    err = fs.write_all(sys.fs, path, bytes)
    if err != ok { return 1 }
    data, err2 := fs.read_all(sys.fs, sys.alloc, path)
    if err2 != ok { return 2 }
    _ = fmt.print(w, "read % bytes: %", len(data), data[0] == 'l')
    _ = fmt.print(w, "\n")
    unsafe { sys.alloc.free(sys.alloc.data, raw.slice_block(data)) }
    f, err3 := fs.open(sys.fs, path, .append)
    if err3 != ok { return 3 }
    _ = fs.write(sys.fs, f, bytes[..1])
    unsafe { sys.alloc.free(sys.alloc.data, raw.slice_block(bytes)) }
    _ = fs.close(sys.fs, f)
    f2, _ := fs.open(sys.fs, path, .read)
    n, _ := sys.fs.size(sys.fs.data, f2)
    _ = fs.close(sys.fs, f2)
    _ = fmt.print(w, "size %\n", n)
    if sys.fs.remove(sys.fs.data, path) != ok { return 4 }
    _, err4 := fs.open(sys.fs, path, .read)
    _ = fmt.print(w, "after remove: %\n", err4)
    names, err5 := fs.list_dir(sys.fs, sys.alloc, "listing")
    if err5 != ok { return 5 }
    for name in names { _ = fmt.print(w, "entry %\n", name) }
    fs.free_list(sys.alloc, names)
    _, err6 := fs.list_dir(sys.fs, sys.alloc, "no_such_dir")
    _ = fmt.print(w, "missing dir: %\n", err6)
    if v := proc.env(sys.process, "W_TEST_UNSET_VARIABLE") { _ = fmt.print(w, "bad %\n", v) } else { _ = fmt.print(w, "unset\n") }
    t0 := time.monotonic_ns(sys.clock)
    t1 := time.monotonic_ns(sys.clock)
    _ = fmt.print(w, "clock ok: % %\n", t1 >= t0, time.wall_ns(sys.clock) > 1600000000000000000)
    _ = io.write_str(sys.stderr, "to stderr\n")
    return 0
}
raw :: import "std/raw"
