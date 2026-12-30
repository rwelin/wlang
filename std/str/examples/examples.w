// The examples of std/str, shown in its reference (std/STYLE.md §11).
str :: import "std/str"

test "example: str" (sys: *System) {
    s, err := str.clone(sys.alloc, "héllo")
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(len(s) == 6 && str.starts_with(s, "hé") && unwrap(str.find(s, "llo")) == 3)
    r, size := str.decode(s, 1)
    assert(r == 'é' && size == 2)
}

test "example: str.from_bytes" (sys: *System) {
    bad := [3]u8.{ 'a', 0xFF, 'b' }
    _, err, d := str.from_bytes(sys.alloc, bad[..])
    assert(err == str.InvalidUtf8 && d.offset == 1)
}

test "example: str.builder" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    for i in 0..3 {
        err := str.append_int(&b, i)
        if err == ok { err = str.append(&b, ",") }
        assert(err == ok)
    }
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "0,1,2,")
}
