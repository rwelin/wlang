// The tests of std/encoding/utf16 (the examples of RFC 2781 §2.1 and
// Unicode's).
testing :: import "std/testing"

test "encode and decode" (sys: *System) {
    s := "a\u{E9}\u{6C34}\u{1D11E}\u{10FFFF}"
    want := [6]u16.{ 0x61, 0xE9, 0x6C34, 0xD834, 0xDD1E, 0xDBFF }
    assert(encoded_len(s) == 7)
    u, err := encode(sys.alloc, s)
    assert(err == ok && len(u) == 7 && u[6] == 0xDFFF)
    for x, i in want { assert(u[i] == x) }
    back, e2 := decode(sys.alloc, u)
    assert(e2 == ok && back == s)
    str.free(sys.alloc, back)
    mem.free_slice(sys.alloc, u)
    e, e3 := decode(sys.alloc, []u16.{})
    assert(e3 == ok && e == "")
}

test "unpaired surrogates" (sys: *System) {
    lone := [3]u16.{ 0x61, 0xD800, 0x62 }
    _, err, d := decode(sys.alloc, lone[..])
    assert(err == InvalidData && d.index == 1)
    low := [2]u16.{ 0xDC00, 0xD800 }
    _, err, d = decode(sys.alloc, low[..])
    assert(err == InvalidData && d.index == 0)
    end := [2]u16.{ 0x61, 0xDBFF }
    _, err, d = decode(sys.alloc, end[..])
    assert(err == InvalidData && d.index == 1)
}

test "decode runs out of memory cleanly" (sys: *System) {
    units := [40]u16.{}
    for i in 0..40 { units[i] = 0x6C34 }
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)
        a := testing.allocator(&f)
        s, err := decode(&a, units[..])
        if err == ok {
            assert(str.rune_count(s) == 40)
            str.free(&a, s)
            break
        }
        assert(err == testing.OutOfMemory)
        n += 1
    }
    assert(n > 0)
}

test "show" (sys: *System) {
    b := str.builder(sys.alloc)
    w := str.builder_writer(&b)
    e := show(&w, InvalidData, Detail.{ index = 7 })
    assert(e == ok)
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "unit 7: invalid data")
}
