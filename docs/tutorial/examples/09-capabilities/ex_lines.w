fmt :: import "std/fmt"
io  :: import "std/io"

// The state of a writer that only counts the lines written to it.
Lines :: struct { count: int }

count_bytes :: fn(l: *Lines, bytes: []u8) {
    for b in bytes {
        if b == '\n' { l.count += 1 }
    }
}

lines_write :: fn(data: any, bytes: []u8) -> Error {
    count_bytes(from_any(Lines, data), bytes)
    return ok
}

lines_write_str :: fn(data: any, s: string) -> Error {
    l := from_any(Lines, data)
    for c in s {
        if c == '\n' { l.count += 1 }
    }
    return ok
}

main :: fn(sys: *System) -> int {
    state := Lines.{}
    w := io.Writer.{ data = to_any(&state), write = lines_write, write_str = lines_write_str }
    for i in 0..3 {
        _ = fmt.print(&w, "line %\n", i)
    }
    _ = fmt.print(sys.stdout, "% lines\n", state.count)
    return 0
}
