// rules: err.detail.identity err.detail.bind type.fn.identity
// kind: run
// a detail is received through a function value and through a member of
// a capability struct; fn() -> Error and fn() -> Error(NoDetail) are the
// same type
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub code: int }
Source :: struct {
    pub data: any
    pub next: fn(data: any) -> (int, Error(D))
}
Count :: struct { n: int }
count_next :: fn(data: any) -> (int, Error(D)) {
    c := from_any(Count, data)
    c.n += 1
    if c.n > 2 { return _, Bad, D.{ code = c.n } }
    return c.n, ok
}
plain :: fn() -> Error { return Bad }
main :: fn(sys: *System) -> int {
    c := Count.{}
    s := Source.{ data = to_any(&c), next = count_next }
    f := count_next
    v1, e1, d1 := s.next(s.data)
    v2, e2, d2 := f(s.data)
    _, e3, d3 := s.next(s.data)
    _ = fmt.print(sys.stdout, "% % % % % % % %\n", v1, e1, d1.code, v2, e2, d2.code, e3, d3.code)
    g : fn() -> Error(NoDetail) = plain
    h : fn() -> Error = g
    e4, _ := h()
    _ = fmt.print(sys.stdout, "% %\n", e4, type_of(g) == type_of(plain))
    return 0
}
