// The tests of std/bin.
str :: import "std/str"

test "equal and index over every bytes-like type" {
    raw := [5]u8.{ 'h', 'e', 'l', 'l', 'o' }
    s := "hello"
    b := cast(bytes, "hello")
    assert(equal(raw[..], s) && equal(s, b) && equal(b, raw[..]) && !equal(s, "hell") && !equal(raw[..], "hellx"))
    assert(unwrap(index(s, raw[2..4], 0)) == 2 && unwrap(index(b, "l", 3)) == 3 && index(raw[..], "lo", 4) == none)
    assert(unwrap(index(s, "", 5)) == 5)
}

test "endian" {
    buf: [8]u8
    put_le_u32(buf[..], 0, 0x0403_0201)
    assert(buf[0] == 1 && buf[3] == 4 && le_u32(buf[..], 0) == 0x0403_0201 && be_u32(buf[..], 0) == 0x0102_0304)
    put_be_u64(buf[..], 0, 0x0102_0304_0506_0708)
    assert(buf[0] == 1 && buf[7] == 8 && be_u64(buf[..], 0) == 0x0102_0304_0506_0708)
    assert(le_u64(buf[..], 0) == 0x0807_0605_0403_0201)
    put_le_u16(buf[..], 6, 0xBEEF)
    assert(le_u16(buf[..], 6) == 0xBEEF && be_u16(buf[..], 6) == 0xEFBE)
    put_be_u16(buf[..], 0, 0x1234)
    put_le_u64(buf[..], 0, 0x1122_3344_5566_7788)
    put_be_u32(buf[..], 4, 0xA0B0_C0D0)
    assert(le_u32(buf[..], 0) == 0x5566_7788 && buf[4] == 0xA0 && le_u16("\x01\x02", 0) == 0x0201)
}

test "varints" {
    buf: [20]u8
    vals := [6]u64.{ 0, 1, 127, 128, 300, 0xFFFF_FFFF_FFFF_FFFF }
    lens := [6]int.{ 1, 1, 1, 2, 2, 10 }
    for v, i in vals {
        n := put_uvarint(buf[..], 3, v)
        assert(n == lens[i])
        x, m, err := uvarint(buf[..], 3)
        assert(err == ok && x == v && m == n)
    }
    svals := [5]i64.{ 0, -1, 1, -64, -9223372036854775807 - 1 }
    for v in svals {
        n := put_varint(buf[..], 0, v)
        x, m, err := varint(buf[..], 0)
        assert(err == ok && x == v && m == n)
    }
    n := put_varint(buf[..], 0, -2)
    assert(n == 1 && buf[0] == 3)
    cut := [2]u8.{ 0x80, 0x80 }
    _, _, err, d := uvarint(cut[..], 0)
    assert(err == UnexpectedEof && d.offset == 0)
    long := [10]u8.{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x02 }
    _, _, err, d = uvarint(long[..], 0)
    assert(err == InvalidData)
}

test "show" (sys: *System) {
    b := str.builder(sys.alloc)
    w := str.builder_writer(&b)
    e := show(&w, UnexpectedEof, Detail.{ offset = 7 })
    assert(e == ok)
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "varint at byte 7: unexpected end of input")
}
