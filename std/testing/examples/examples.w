// The examples of std/testing, shown in its reference (std/STYLE.md §11).
testing :: import "std/testing"
list    :: import "std/list"
io      :: import "std/io"

test "example: testing.failing" (sys: *System) {
    // an OOM sweep: every allocation of the operation fails once
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)
        a := testing.failing_allocator(&f)
        l: list.List(int) = list.init(&a)
        err := ok
        for i in 0..20 {
            if err == ok { err = list.push(&l, i) }
        }
        list.release(&l)
        if err == ok { break }
        assert(err == testing.OutOfMemory)
        n += 1
    }
    assert(n == 4)      // 4, 8, 16 and 32 elements
}

test "example: testing.faulty_reader" {
    data := [5]u8.{ 1, 2, 3, 4, 5 }
    f := testing.Faulty.{ b = data[..], chunk = 2, fail_at = 3 }
    r := testing.faulty_reader(&f)
    buf: [8]u8
    n, err := io.read(&r, buf[..])
    assert(n == 2 && err == ok)
    n, err = io.read(&r, buf[..])
    assert(n == 1 && err == ok)
    n, err = io.read(&r, buf[..])
    assert(n == 0 && err == testing.IoFailure)
}
