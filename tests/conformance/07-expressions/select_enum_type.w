// rules: expr.select.kinds expr.select.type_names
// kind: run
fmt :: import "std/fmt"
E :: enum { a; b }
U :: union { n: int; z }
main :: fn(sys: *System) -> int {
    t :: E
    e := t.b
    u := U.n(4)
    z := U.z
    _ = fmt.print(sys.stdout, "% % %\n", e == E.b, unwrap(u.n), z.n == none)
    return 0
}
