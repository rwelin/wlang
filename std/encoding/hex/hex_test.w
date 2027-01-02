// The tests of std/encoding/hex (RFC 4648 §10 vectors).
str :: import "std/str"

test "RFC 4648 base16 vectors" (sys: *System) {
    ins := [7]string.{ "", "f", "fo", "foo", "foob", "fooba", "foobar" }
    outs := [7]string.{ "", "66", "666f", "666f6f", "666f6f62", "666f6f6261", "666f6f626172" }
    for x, i in ins {
        e, err := encode(sys.alloc, x)
        assert(err == ok && e == outs[i])
        str.free(sys.alloc, e)
        d, err2 := decode(sys.alloc, cast(bytes, outs[i]))
        assert(err2 == ok && bin.equal(d, x))
        mem.free_slice(sys.alloc, d)
    }
}

test "decoding: case and errors" (sys: *System) {
    buf: [8]u8
    n, err := decode_into(buf[..], "DEADbeef")
    assert(err == ok && n == 4 && buf[0] == 0xDE && buf[3] == 0xEF)
    _, err, d := decode_into(buf[..], "12x4")
    assert(err == InvalidData && d.offset == 2)
    _, err, d = decode_into(buf[..], "123")
    assert(err == UnexpectedEof && d.offset == 3)
    _, err, d = decode_into(buf[..], "12g")
    assert(err == InvalidData && d.offset == 2)
    _, e2, d2 := decode(sys.alloc, "0g")
    assert(e2 == InvalidData && d2.offset == 1)
    _, e2, d2 = decode(sys.alloc, "0")
    assert(e2 == UnexpectedEof && d2.offset == 1)
}

test "show" (sys: *System) {
    b := str.builder(sys.alloc)
    w := str.builder_writer(&b)
    e := show(&w, InvalidData, Detail.{ offset = 7 })
    assert(e == ok)
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "byte 7: invalid data")
}
