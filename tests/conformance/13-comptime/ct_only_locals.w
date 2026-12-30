// rules: ct.only.types ct.only.body ct.only.fn
// kind: run
// A function with a compile-time-only signature may have locals, fields
// and results of compile-time-only types; it runs at compile time.
fmt :: import "std/fmt"
Pair :: struct { t: type; n: int }
pairs :: fn(a: type, b: type) -> [2]Pair {
    xs := [2]Pair.{ Pair.{ t = a, n = size_of(a) }, Pair.{ t = b, n = size_of(b) } }
    xs[0].t = a     // a field of type type, assigned
    return xs
}
bigger :: fn($a: type, $b: type) -> type {
    ps := pairs(a, b)
    if ps[0].n >= ps[1].n { return ps[0].t }
    return ps[1].t
}
B :: bigger(u16, [3]u8)
main :: fn(sys: *System) -> int {
    x: B
    _ = fmt.print(sys.stdout, "% % %\n", type_name(B), size_of(B), len(x))
    return 0
}
