// rules: expr.addr.place mem.check.shared_gen expr.place.def
// kind: run
fmt :: import "std/fmt"
P :: struct { a: int; b: [2]int }
main :: fn(sys: *System) -> int {
    p := P.{ a = 1 }
    pa := &p.a
    pb := &p.b[1]
    pp := &p
    pa.* = 10
    pb.* = 20
    q := &pp.b
    q[0] = 30
    _ = fmt.print(sys.stdout, "% % %\n", p.a, p.b[0], p.b[1])
    return 0
}
