// The tests of std/encoding/base64 (RFC 4648 §10 vectors).
str :: import "std/str"

INS :: [7]string.{ "", "f", "fo", "foo", "foob", "fooba", "foobar" }

check :: fn(a: *Allocator, enc: Encoding, outs: [7]string) {
    for x, i in INS {
        e, err := encode(a, enc, x)
        if err != ok || e != outs[i] { panic("encode(%): %", x, e) }
        str.free(a, e)
        d, err2 := decode(a, enc, outs[i])
        if err2 != ok || !bin.equal(d, x) { panic("decode(%): %", outs[i], err2) }
        mem.free_slice(a, d)
    }
}

test "RFC 4648 vectors" (sys: *System) {
    check(sys.alloc, STD, [7]string.{ "", "Zg==", "Zm8=", "Zm9v", "Zm9vYg==", "Zm9vYmE=", "Zm9vYmFy" })
    check(sys.alloc, RAW_STD, [7]string.{ "", "Zg", "Zm8", "Zm9v", "Zm9vYg", "Zm9vYmE", "Zm9vYmFy" })
}

test "the URL alphabet" (sys: *System) {
    b := [3]u8.{ 0xFB, 0xFF, 0xBF }
    s, err := encode(sys.alloc, STD, b[..])
    assert(err == ok && s == "+/+/")
    str.free(sys.alloc, s)
    s, err = encode(sys.alloc, URL, b[..])
    assert(err == ok && s == "-_-_")
    str.free(sys.alloc, s)
    buf: [3]u8
    n, e2 := decode_into(buf[..], RAW_URL, "-_-_")
    assert(e2 == ok && n == 3 && buf[0] == 0xFB)
    _, e2, d := decode_into(buf[..], STD, "-_-_")
    assert(e2 == InvalidData && d.offset == 0)
}

test "strict decoding" {
    buf: [16]u8
    _, err, d := decode_into(buf[..], STD, "Zg=")
    assert(err == UnexpectedEof && d.offset == 3)
    _, err, d = decode_into(buf[..], STD, "Zg")
    assert(err == UnexpectedEof && d.offset == 2)
    _, err, d = decode_into(buf[..], STD, "Zh==")
    assert(err == InvalidData && d.offset == 1)
    _, err, d = decode_into(buf[..], STD, "Zg==Zg==")
    assert(err == InvalidData && d.offset == 4)
    _, err, d = decode_into(buf[..], STD, "Z===")
    assert(err == InvalidData && d.offset == 1)
    _, err, d = decode_into(buf[..], STD, "Z")
    assert(err == UnexpectedEof && d.offset == 1)
    _, err, d = decode_into(buf[..], STD, "Zm9v\nYg==")
    assert(err == InvalidData && d.offset == 4)
    _, err, d = decode_into(buf[..], RAW_STD, "Zg==")
    assert(err == InvalidData && d.offset == 2)
    _, err, d = decode_into(buf[..], STD, "=")
    assert(err == InvalidData && d.offset == 0)
    n, e2 := decode_into(buf[..], STD, "")
    assert(e2 == ok && n == 0)
}

test "lengths" {
    for n in 0..20 {
        assert(decoded_len(STD, encoded_len(STD, n)) >= n && decoded_len(RAW_STD, encoded_len(RAW_STD, n)) == n)
    }
}

test "show" (sys: *System) {
    b := str.builder(sys.alloc)
    w := str.builder_writer(&b)
    e := show(&w, UnexpectedEof, Detail.{ offset = 7 })
    assert(e == ok)
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "byte 7: unexpected end of input")
}
