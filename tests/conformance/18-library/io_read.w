// rules: std.io.read_full std.io.read_all
// kind: run
// reading exactly n bytes and reading everything, from a source that
// returns at most 3 bytes per read and may fail at an offset
fmt :: import "std/fmt"
io  :: import "std/io"
mem :: import "std/mem"

Src :: struct { b: []u8; pos: int; fail_at: int }

src_read :: fn(data: any, buf: []u8) -> (n: int, err: Error) {
    s := from_any(Src, data)
    if s.pos == s.fail_at { return 0, io.Unsupported }
    k := min(min(len(buf), 3), len(s.b) - s.pos)
    if s.fail_at > s.pos { k = min(k, s.fail_at - s.pos) }
    for i in 0..k { buf[i] = s.b[s.pos + i] }
    s.pos += k
    return k, ok
}

main :: fn(sys: *System) -> int {
    data: [10]u8
    for i in 0..10 { data[i] = truncate(u8, cast(u64, 'a' + i)) }
    s := Src.{ b = data[..], fail_at = -1 }
    r := io.Reader.{ data = to_any(&s), read = src_read }
    buf: [4]u8
    e1 := io.read_full(&r, buf[..])
    e2 := io.read_full(&r, buf[..])
    e3 := io.read_full(&r, buf[..])
    e4 := io.read_full(&r, buf[..])
    _ = fmt.print(sys.stdout, "% % % % %\n", e1, e2, e3, e4, buf[1])
    s = Src.{ b = data[..], fail_at = 5 }
    e5 := io.read_full(&r, buf[..])
    e6 := io.read_full(&r, buf[..])
    _ = fmt.print(sys.stdout, "% %\n", e5, e6)
    for limit in 9..12 {
        s = Src.{ b = data[..], fail_at = -1 }
        all, err := io.read_all(&r, sys.alloc, limit)
        _ = fmt.print(sys.stdout, "limit %: % %\n", limit, err, len(all))
        if err == ok { mem.free_slice(sys.alloc, all) }
    }
    s = Src.{ b = data[..], fail_at = 7 }
    _, e7 := io.read_all(&r, sys.alloc, 100)
    s = Src.{ b = data[..0], fail_at = -1 }
    none_, e8 := io.read_all(&r, sys.alloc, 0)
    _ = fmt.print(sys.stdout, "% % %\n", e7, e8, len(none_))
    return 0
}
