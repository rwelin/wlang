// The examples of std/io, shown in its reference (std/STYLE.md §11).
io   :: import "std/io"
mem  :: import "std/mem"
list :: import "std/list"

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
    bs := [2]u8.{ 1, 2 }
    err = io.write(&w, bs[..])
    assert(err == io.Unsupported)
}

test "example: io.read_all" (sys: *System) {
    data := [5]u8.{ 'h', 'e', 'l', 'l', 'o' }
    src := io.BytesReader.{ b = data[..] }
    r := io.bytes_reader(&src)
    all, err := io.read_all(&r, sys.alloc, 1 << 20)
    assert(err == ok && len(all) == 5)
    mem.free_slice(sys.alloc, all)
}

test "example: io.list_writer" (sys: *System) {
    l: list.List(u8) = list.init(sys.alloc)
    defer list.release(&l)
    w := io.list_writer(&l)
    err := io.write_str(&w, "abc")
    assert(err == ok && list.count(&l) == 3)
}

test "example: io.count_writer" {
    n := 0
    w := io.count_writer(&n)
    err := io.write_str(&w, "twelve bytes")
    assert(err == ok && n == 12)
}
