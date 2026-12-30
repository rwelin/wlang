// The examples of std/encoding/base64, shown in its reference (std/STYLE.md §11).
base64 :: import "std/encoding/base64"
str    :: import "std/str"
mem    :: import "std/mem"

test "example: base64" (sys: *System) {
    s, err := base64.encode(sys.alloc, base64.STD, "hello")
    assert(err == ok && s == "aGVsbG8=")
    str.free(sys.alloc, s)
    b, e2 := base64.decode(sys.alloc, base64.STD, "aGVsbG8=")
    assert(e2 == ok && len(b) == 5 && b[4] == 'o')
    mem.free_slice(sys.alloc, b)
}

test "example: base64.encode_into" {
    buf: [8]u8
    n := base64.encode_into(buf[..], base64.RAW_URL, "\x7f\x7f")
    assert(n == base64.encoded_len(base64.RAW_URL, 2) && n == 3 && buf[0] == 'f')
}
