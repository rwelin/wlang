// rules: syn.exprlist.trailing syn.simple.shape
// kind: run
fmt :: import "std/fmt"
bump :: fn(p: *int) { p.* += 1 }
one :: fn() -> int { return 1 }
main :: fn(sys: *System) -> int {
    x := 0
    bump(&x),;
    { bump(&x), }
    y := 0
    y, = one()
    _ = fmt.print(sys.stdout, "% %\n", x, y)
    return 0
}
