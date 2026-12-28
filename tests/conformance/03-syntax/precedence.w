// rules: syn.prec.table expr.untyped.default
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := 2
    b := 3
    c := 4
    // * and & bind tighter than +, | and ^
    _ = fmt.print(sys.stdout, "% % % %\n", a + b * c, a * b + c, 6 & 3 + 1, 6 | 3 * 2)
    // << and >> are at the level of *: 1 + 1 << 2 is 1 + (1 << 2)
    _ = fmt.print(sys.stdout, "% % %\n", 1 + 1 << 2, 16 >> 1 + 1, 7 ^ 1 & 3)
    // left associativity
    _ = fmt.print(sys.stdout, "% % %\n", 20 - 5 - 3, 64 / 4 / 2, 2 - 3 +% 4)
    // comparison binds weaker than arithmetic, && weaker than ==, || weakest
    _ = fmt.print(sys.stdout, "% %\n", a + 1 == b, a == 2 || b == 0 && c == 0)
    t := true
    f := false
    _ = fmt.print(sys.stdout, "% %\n", t || f && f, !t || t)
    // prefix binds tighter than binary; postfix tighter than prefix
    xs := [3]int.{ 1, 2, 3 }
    _ = fmt.print(sys.stdout, "% % %\n", -xs[1] * 2, -a * -b, ~0 & 0xF)
    return 0
}
