// rules: type.fn.identity type.fn.value
// kind: run
fmt :: import "std/fmt"
add :: fn(a: int, b: int) -> int { return a + b }
sub :: fn(x: int, y: int) -> int { return x - y }
main :: fn(sys: *System) -> int {
    f : fn(p: int, q: int) -> int = add    // parameter names are not part of the type
    g := f
    f = sub
    _ = fmt.print(sys.stdout, "% % % %\n", f(5, 3), g(5, 3), f == sub, f == g)
    _ = fmt.print(sys.stdout, "%\n", type_of(add) == type_of(sub))
    return 0
}
