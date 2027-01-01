// The tests of std/io.
testing :: import "std/testing"

DATA :: "0123456789abcdefghijklmnopqrstuvwxyz"

data :: fn(b: *[64]u8) -> []u8 {
    for i in 0..len(DATA) { b[i] = DATA[i] }
    return b[..len(DATA)]
}

test "read_full" {
    storage: [64]u8
    f := testing.Faulty.{ b = data(&storage), chunk = 3 }
    r := testing.faulty_reader(&f)
    buf: [10]u8
    err := read_full(&r, buf[..])
    assert(err == ok && buf[9] == '9')
    err = read_full(&r, buf[..])
    assert(err == ok && buf[0] == 'a')
    big: [20]u8
    err = read_full(&r, big[..])
    assert(err == UnexpectedEof)
    err = read_full(&r, buf[..])
    assert(err == End)
    f.pos = 0
    f.fail_at = 5
    err = read_full(&r, buf[..])
    assert(err == testing.IoFailure)
}

test "read_all in short reads, with a limit and failing allocations" (sys: *System) {
    storage: [64]u8
    for limit in 36..38 {
        n := 0
        while true {
            fa := testing.failing(sys.alloc, n)
            a := testing.failing_allocator(&fa)
            f := testing.Faulty.{ b = data(&storage), chunk = 1 }
            r := testing.faulty_reader(&f)
            b, err := read_all(&r, &a, limit)
            if err == ok {
                assert(len(b) == 36 && b[35] == 'z')
                mem.free_slice(&a, b)
                break
            }
            assert(err == testing.OutOfMemory)
            n += 1
        }
        assert(n == 1)
    }
    f := testing.Faulty.{ b = data(&storage), chunk = 7 }
    r := testing.faulty_reader(&f)
    _, err := read_all(&r, sys.alloc, 35)
    assert(err == LimitExceeded)
    f = testing.Faulty.{ b = data(&storage), fail_at = 20 }
    _, err = read_all(&r, sys.alloc, 100)
    assert(err == testing.IoFailure)
    f = testing.Faulty.{ b = data(&storage)[..0] }
    e, err2 := read_all(&r, sys.alloc, 0)
    assert(err2 == ok && len(e) == 0)
}

test "copy, discard, bytes_reader and list_writer" (sys: *System) {
    storage: [64]u8
    br := BytesReader.{ b = data(&storage) }
    r := bytes_reader(&br)
    count := 0
    w := discard(&count)
    buf: [5]u8
    n, err := copy(&w, &r, buf[..])
    assert(err == ok && n == 36 && count == 36 && br.pos == 36)
    err = write_str(&w, "ab")
    assert(err == ok && count == 38)
    l: list.List(u8) = list.init(sys.alloc)
    defer list.release(&l)
    lw := list_writer(&l)
    br.pos = 30
    n, err = copy(&lw, &r, buf[..])
    assert(err == ok && n == 6 && list.count(&l) == 6)
    err = write_str(&lw, "!")
    assert(err == ok && list.items(&l)[6] == '!' && list.items(&l)[0] == 'u')
}
