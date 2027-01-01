fmt :: import "std/fmt"
io  :: import "std/io"

// Writes one line per name. All it can do is write to w.
greet :: fn(w: *io.Writer, names: []string) -> Error {
    for name in names {
        fmt.print(w, "hello, %!\n", name) else err { return err }
    }
    return ok
}

DiskFull :: error "disk full"

// The state of a fake writer that accepts limit bytes, then fails.
Full :: struct {
    limit:   int
    written: int
}

take :: fn(f: *Full, n: int) -> Error {
    if f.written + n > f.limit { return DiskFull }
    f.written += n
    return ok
}

full_write :: fn(data: any, bytes: []u8) -> Error {
    return take(from_any(Full, data), len(bytes))
}

full_write_str :: fn(data: any, s: string) -> Error {
    return take(from_any(Full, data), len(s))
}

main :: fn(sys: *System) -> int {
    names := [_]string.{ "Ada", "Grace", "Barbara" }
    _ = greet(sys.stdout, names[..])

    state := Full.{ limit = 30 }
    w := io.Writer.{ data = to_any(&state), write = full_write, write_str = full_write_str }
    err := greet(&w, names[..])
    _ = fmt.print(sys.stdout, "on a full disk: %, after % bytes\n", error_message(err), state.written)
    return 0
}
