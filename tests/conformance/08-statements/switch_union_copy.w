// rules: stmt.switch.union mem.variant.no_ref
// kind: run
// the binding is a copy of the payload; to change a payload, assign the
// whole union
fmt :: import "std/fmt"
P :: struct { n: int }
U :: union { p: P; z }
main :: fn(sys: *System) -> int {
    u := U.p(P.{ n = 1 })
    switch u {
    case .p(v):
        u = U.p(P.{ n = v.n + 1 })
        _ = fmt.print(sys.stdout, "% ", v.n)
    case .z:
    }
    _ = fmt.print(sys.stdout, "%\n", unwrap(u.p).n)
    return 0
}
