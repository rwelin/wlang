// rules: type.any.consume type.any.produce type.any.eq generic.any.to
// kind: run
fmt :: import "std/fmt"
P :: struct { x: int }
main :: fn(sys: *System) -> int {
    p := P.{ x = 3 }
    a := to_any(&p)
    n := 5
    b := to_any(&n)
    _ = fmt.print(sys.stdout, "% % % %\n", any_is(a, P), any_is(a, int), any_type_name(a), any_type_name(b))
    _ = fmt.print(sys.stdout, "% %\n", any_id(a) != any_id(b), any_id(a) == any_id(to_any(&p)))
    q := from_any(P, a)
    q.x = 9
    _ = fmt.print(sys.stdout, "% %\n", p.x, a == to_any(&p))
    xs : [2]any = .{ a, b }
    _ = fmt.print(sys.stdout, "% %\n", len(xs), size_of(?any))
    return 0
}
