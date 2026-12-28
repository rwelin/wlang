// rules: type.float.cmp type.float.neg type.float.notrap type.float.ieee
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    zero := 0.0
    nan := zero / zero
    inf := 1.0 / zero
    _ = fmt.print(sys.stdout, "% % % %\n", nan == nan, nan != nan, nan < 1.0, nan >= 1.0)
    _ = fmt.print(sys.stdout, "% % % %\n", inf, -inf, inf > 1.0e308, -zero)
    _ = fmt.print(sys.stdout, "% % %\n", 0.0 == -0.0, -(-1.5), nan)
    x : f32 = 16777216.0
    y : f32 = 1.0
    _ = fmt.print(sys.stdout, "% %\n", x + y == x, 0.1 + 0.2 == 0.3)
    return 0
}
