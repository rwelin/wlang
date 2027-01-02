// The tests of std/bufio.
testing :: import "std/testing"

TEXT :: "first line\r\nsecond\n\na last line without LF"

// The bytes of TEXT.
text :: fn(b: *[64]u8) -> []u8 {
    for i in 0..len(TEXT) { b[i] = TEXT[i] }
    return b[..len(TEXT)]
}

is :: fn(v: []u8, s: string) -> bool {
    if len(v) != len(s) { return false }
    for i in 0..len(s) {
        if v[i] != s[i] { return false }
    }
    return true
}

test "lines in reads of every size" {
    storage: [64]u8
    data := text(&storage)
    for chunk in 1..len(data) + 1 {
        f := testing.Faulty.{ b = data, chunk = chunk }
        r := testing.reader(&f)
        buf: [16]u8
        inp := input(&r, buf[..])
        l, err := read_line(&inp)
        assert(err == ok && is(l, "first line"))
        l, err = read_line(&inp)
        assert(err == ok && is(l, "second"))
        l, err = read_line(&inp)
        assert(err == ok && len(l) == 0)
        l, err = read_line(&inp)
        assert(err == LimitExceeded && len(l) == 0)
        // the long line is still there: read it in pieces
        n, e2 := read(&inp, buf[..8])
        assert(e2 == ok && n == 8 && buf[0] == 'a')
        l, err = read_line(&inp)
        assert(err == ok && is(l, "ine without LF"))
        l, err = read_line(&inp)
        assert(err == End)
        l, err = read_line(&inp)
        assert(err == End)
    }
}

test "the longest line is len(buf) - 1 bytes" {
    storage: [64]u8
    for i in 0..64 { storage[i] = 'x' }
    storage[15] = '\n'                      // a 15-byte line, then a 16-byte one
    storage[32] = '\n'
    for last in 46..48 {                    // a last line of 14 or 15 bytes
        f := testing.Faulty.{ b = storage[..last + 1], chunk = 64 }
        r := testing.reader(&f)
        buf: [16]u8
        inp := input(&r, buf[..])
        l, err := read_until(&inp, '\n')
        assert(err == ok && len(l) == 15)
        l, err = read_until(&inp, '\n')
        assert(err == LimitExceeded)
        n, e2 := read(&inp, buf[..1])
        assert(e2 == ok && n == 1)
        l, err = read_until(&inp, '\n')
        assert(err == ok && len(l) == 15)
        l, err = read_until(&inp, '\n')
        assert(err == ok && len(l) == last - 32)
        l, err = read_until(&inp, '\n')
        assert(err == End)
    }
    // a last line of 16 bytes without its delimiter does not fit either
    f := testing.Faulty.{ b = storage[16..32], chunk = 64 }
    r := testing.reader(&f)
    buf: [16]u8
    inp := input(&r, buf[..])
    _, err := read_until(&inp, '\n')
    assert(err == LimitExceeded)
}

test "read_byte, peek and read" {
    storage: [64]u8
    data := text(&storage)
    f := testing.Faulty.{ b = data, chunk = 3 }
    r := testing.reader(&f)
    buf: [16]u8
    inp := input(&r, buf[..])
    c, err := read_byte(&inp)
    assert(err == ok && c == 'f')
    v, e2 := peek(&inp, 9)
    assert(e2 == ok && is(v, "irst line"))
    out: [64]u8
    n, e3 := read(&inp, out[..])     // large: the buffered bytes first
    assert(e3 == ok && n >= 9 && n <= 15 && out[0] == 'i')
    total := 1 + n
    while true {
        k, e4 := read(&inp, out[..])
        assert(e4 == ok)
        if k == 0 { break }
        total += k
    }
    assert(total == len(TEXT))
    _, e5 := read_byte(&inp)
    assert(e5 == End)
    v, e2 = peek(&inp, 1)
    assert(e2 == End && len(v) == 0)
}

test "peek near the end" {
    data := [3]u8.{ 1, 2, 3 }
    f := testing.Faulty.{ b = data[..], chunk = 1 }
    r := testing.reader(&f)
    buf: [16]u8
    inp := input(&r, buf[..])
    v, err := peek(&inp, 5)
    assert(err == UnexpectedEof && len(v) == 3 && v[2] == 3)
}

test "a failing source" {
    storage: [64]u8
    data := text(&storage)
    f := testing.Faulty.{ b = data, chunk = 5, fail_at = 15 }
    r := testing.reader(&f)
    buf: [16]u8
    inp := input(&r, buf[..])
    l, err := read_line(&inp)
    assert(err == ok && is(l, "first line"))
    l, err = read_line(&inp)
    assert(err == testing.IoFailure)
    l, err = read_line(&inp)
    assert(err == testing.IoFailure)
    // the bytes before the failure can still be read
    n, e2 := read(&inp, buf[..])
    assert(e2 == ok && n == 3 && buf[0] == 's')
    n, e2 = read(&inp, buf[..])
    assert(e2 == testing.IoFailure && n == 0)
}

// A Writer that keeps what is written in a fixed buffer, and fails once
// it holds `fail` bytes or more.
Sink :: struct { b: [256]u8; n: int; writes: int; fail: int }
sink_write :: fn(data: any, b: []u8) -> Error {
    s := from_any(Sink, data)
    if s.n + len(b) > s.fail { return testing.IoFailure }
    for c in b {
        s.b[s.n] = c
        s.n += 1
    }
    s.writes += 1
    return ok
}
sink_write_str :: fn(data: any, str: string) -> Error {
    s := from_any(Sink, data)
    if s.n + len(str) > s.fail { return testing.IoFailure }
    for i in 0..len(str) {
        s.b[s.n] = str[i]
        s.n += 1
    }
    s.writes += 1
    return ok
}

test "output" {
    s := Sink.{ fail = 1000 }
    w := Writer.{ data = to_any(&s), write = sink_write, write_str = sink_write_str }
    buf: [16]u8
    out := output(&w, buf[..])
    for i in 0..10 {
        err := write_byte(&out, '0' + truncate(u8, i))
        assert(err == ok)
    }
    err := write_str(&out, "abcdefgh")      // overflows the buffer: one write of the first 10 bytes
    assert(err == ok && s.writes == 1 && s.n == 10)
    err = write_str(&out, "a long string of more than 16 bytes")
    assert(err == ok && s.writes == 3)
    ow := output_writer(&out)
    err = ow.write(ow.data, buf[..0])
    assert(err == ok)
    err = flush(&out)
    assert(err == ok && s.n == 10 + 8 + 35)
}

test "output keeps the first error" {
    s := Sink.{ fail = 15 }
    w := Writer.{ data = to_any(&s), write = sink_write, write_str = sink_write_str }
    buf: [16]u8
    out := output(&w, buf[..])
    err := write_str(&out, "0123456789")
    assert(err == ok)
    err = write_str(&out, "0123456789")
    assert(err == ok && s.n == 10)
    err = write_str(&out, "0123456789")
    assert(err == testing.IoFailure)
    err = write_byte(&out, 'x')
    assert(err == testing.IoFailure)
    err = flush(&out)
    assert(err == testing.IoFailure && s.n == 10)
}
