// rules: lex.float.round lex.float.exponent lex.float.underscore expr.untyped.float
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := 1e3
    b := 2.5E-2
    c := 1_000.000_1
    d : f32 = 0.1                 // rounded to nearest f32
    e := 1e+2
    f := 0.1                      // rounded to nearest f64
    _ = fmt.print(sys.stdout, "% % % % % %\n", a, b, c, cast(f64, d), e, f)   // d exactly
    g : f64 = 9007199254740993.0  // halfway: rounds to even
    _ = fmt.print(sys.stdout, "%\n", g)
    return 0
}
