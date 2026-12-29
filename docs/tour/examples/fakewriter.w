fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

greet :: fn(w: *io.Writer, name: string) -> Error {
    return fmt.print(w, "hello, %!\n", name)
}

// A Writer that appends to a str.Builder: a capability is just a struct.
sb_write_str :: fn(data: any, s: string) -> Error {
    return str.append(from_any(str.Builder, data), s)
}
sb_write :: fn(data: any, bytes: []u8) -> Error { return ok }   // unused here

test "greet writes a greeting" (sys: *System) {
    b := str.builder(sys.alloc)
    w := io.Writer.{ data = to_any(&b), write = sb_write, write_str = sb_write_str }
    err := greet(&w, "Ada")
    assert(err == ok)
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "hello, Ada!\n", "got %", s)
}
