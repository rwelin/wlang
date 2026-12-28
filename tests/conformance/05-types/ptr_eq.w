// rules: type.ptr.eq type.ptr.autoderef
// kind: run
fmt :: import "std/fmt"
P :: struct { x: int; y: int }
main :: fn(sys: *System) -> int {
    a := P.{ x = 1, y = 1 }
    b := P.{ x = 1, y = 1 }
    p := &a
    q := &a
    r := &b
    arr := [3]int.{ 7, 8, 9 }
    pa := &arr
    _ = fmt.print(sys.stdout, "% % % % %\n", p == q, p == r, p.x == r.x, pa[2], len(pa))
    return 0
}
