// The examples of std/encoding/hex, shown in its reference (std/STYLE.md §11).
hex :: import "std/encoding/hex"
str :: import "std/str"
mem :: import "std/mem"

test "example: hex" (sys: *System) {
    s, err := hex.encode(sys.alloc, "W!")
    assert(err == ok && s == "5721")
    str.free(sys.alloc, s)
    b, e2 := hex.decode(sys.alloc, "C0ffee")
    assert(e2 == ok && len(b) == 3 && b[0] == 0xC0)
    mem.free_slice(sys.alloc, b)
}

test "example: hex.decode_into" {
    buf: [4]u8
    _, err, d := hex.decode_into(buf[..], "12zz")
    assert(err == hex.InvalidData && d.offset == 2)
}
