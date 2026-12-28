// rules: expr.op.types
// kind: run
fmt :: import "std/fmt"
E :: enum { a; b }
f :: fn() {}
g :: fn() {}
main :: fn(sys: *System) -> int {
    x := 3
    p := &x
    e := E.a
    r : rawptr
    o : ?int = none
    _ = fmt.print(sys.stdout, "% % % % % %\n", e == .a, p == &x, f == g, r == r, o == none, int != bool)
    _ = fmt.print(sys.stdout, "% % %\n", 'a' < 'b', 1.5 >= 1.5, ok == ok)
    return 0
}
