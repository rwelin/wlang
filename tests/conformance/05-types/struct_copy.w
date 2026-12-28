// rules: type.struct.fields fn.param.byvalue type.array.value
// kind: run
fmt :: import "std/fmt"
P :: struct { x: int; xs: [2]int }
change :: fn(p: P) -> int {
    q := p
    q.x = 100
    q.xs[0] = 100
    return q.x + q.xs[0]
}
main :: fn(sys: *System) -> int {
    p := P.{ x = 1, xs = .{ 2, 3 } }
    r := change(p)
    _ = fmt.print(sys.stdout, "% % %\n", r, p.x, p.xs[0])
    return 0
}
