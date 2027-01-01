// rules: expr.untyped.float_value lex.float.round
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    // just above the midpoint between 1 and the next f32: rounds up (a
    // rounding by way of f64 would give the midpoint and then 1.0)
    a : f32 = 1.0000000596046447753906250000001
    // exactly the midpoint: ties to even
    b : f32 = 1.000000059604644775390625
    c := 0.1 + 0.2
    // the largest f32 and the largest f64, written with more digits
    d : f32 = 3.4028235677973366e38
    e := 1.7976931348623158e308
    // underflow is not an error
    f := 1e-400
    g := 4.9406564584124654e-324
    _ = fmt.print(sys.stdout, "% % % %\n", a > 1.0, b == 1.0, c == 0.3, c)
    _ = fmt.print(sys.stdout, "% % % %\n", cast(f64, d), e, f, g)   // d exactly
    return 0
}
