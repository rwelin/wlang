// The examples of std/io, shown in its reference (std/STYLE.md §11).
io :: import "std/io"

test "example: io" (sys: *System) {
    err := io.write_str(sys.stdout, "hello\n")
    assert(err == ok)
}

// A Writer that counts the bytes written to it, built from
// io.unsupported_writer.
count_str :: fn(data: any, s: string) -> Error {
    from_any(int, data).* += len(s)
    return ok
}

test "example: io.unsupported_writer" {
    n := 0
    w := io.unsupported_writer(to_any(&n))
    w.write_str = count_str
    err := io.write_str(&w, "four")
    assert(err == ok && n == 4)
    bytes := [2]u8.{ 1, 2 }
    err = io.write(&w, bytes[..])
    assert(err == io.Unsupported)
}
