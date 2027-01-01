// rules: std.fmt.out
// kind: run
// fmt.Out keeps the first error of its writer: nothing is written after
// it, out_error returns it, and out_writer shares it
fmt :: import "std/fmt"
io :: import "std/io"

// A writer that accepts limit bytes in all, then fails.
Full :: struct { limit: int; n: int }
DiskFull :: error "disk full"
full_write :: fn(data: any, b: []u8) -> Error { return take(from_any(Full, data), len(b)) }
full_write_str :: fn(data: any, s: string) -> Error { return take(from_any(Full, data), len(s)) }
take :: fn(f: *Full, k: int) -> Error {
    if f.n + k > f.limit { return DiskFull }
    f.n += k
    return ok
}

main :: fn(sys: *System) -> int {
    o := fmt.out(sys.stdout)
    fmt.put(&o, "a % %\n", 1, true)
    _ = fmt.print(sys.stdout, "ok: %\n", error_name(fmt.out_error(&o)))
    st := Full.{ limit = 5 }
    w := io.Writer.{ data = to_any(&st), write = full_write, write_str = full_write_str }
    f := fmt.out(&w)
    fmt.put(&f, "abc")
    fmt.put(&f, "%", 12345)
    fmt.put(&f, "d")
    ow := fmt.out_writer(&f)
    e := io.write_str(&ow, "e")
    _ = fmt.print(sys.stdout, "full: % % % %\n", st.n, error_name(fmt.out_error(&f)), error_name(e), fmt.out_error(&f) == e)
    g := fmt.out(&w)
    gw := fmt.out_writer(&g)
    st.n = 0
    e1 := io.write_str(&gw, "xyz")
    e2 := io.write_str(&gw, "xyz")
    e3 := io.write_str(&gw, "x")
    _ = fmt.print(sys.stdout, "writer: % % % % %\n", error_name(e1), error_name(e2), error_name(e3), st.n, error_name(fmt.out_error(&g)))
    return 0
}
