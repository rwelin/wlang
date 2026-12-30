// rules: std.math.api std.math.exact
// kind: run
// the std/math functions give the IEEE results, bit for bit, on every
// backend: correctly rounded sqrt and fma, exact rounding functions
fmt :: import "std/fmt"
math :: import "std/math"
io :: import "std/io"
show :: fn(w: *io.Writer, name: string, x: f64) {
    if math.is_nan(x) {
        _ = fmt.print(w, "% nan\n", name)
    } else {
        _ = fmt.print(w, "% % %\n", name, bitcast(u64, x), x)
    }
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    tiny := bitcast(f64, cast(u64, 1))
    xs := [12]f64.{ 0.0, -0.0, 0.5, -0.5, 1.5, 2.5, -2.5, 2.7, 1e300, tiny, math.INF, 4503599627370497.0 }
    for x in xs {
        _ = fmt.print(w, "x = %:\n", x)
        show(w, " sqrt", math.sqrt(x))
        show(w, " floor", math.floor(x))
        show(w, " ceil", math.ceil(x))
        show(w, " trunc", math.trunc(x))
        show(w, " round", math.round(x))
        show(w, " round_even", math.round_even(x))
        show(w, " copysign", math.copysign(1.0, x))
    }
    show(w, "sqrt(2)", math.sqrt(2.0))
    show(w, "sqrt(-1)", math.sqrt(-1.0))
    show(w, "sqrt(max)", math.sqrt(1.7976931348623157e308))
    show(w, "fma(0.1, 10, -1)", math.fma(0.1, 10.0, -1.0))
    show(w, "0.1 * 10 - 1", 0.1 * 10.0 - 1.0)
    x := 1.0000000000000002
    show(w, "fma(x, x, -(1 + 2^-51))", math.fma(x, x, -1.0000000000000004))
    show(w, "fma(huge, 10, -inf)", math.fma(1e308, 10.0, -math.INF))
    show(w, "fma(huge, 10, 0)", math.fma(1e308, 10.0, 0.0))
    show(w, "fma(inf, 0, 1)", math.fma(math.INF, 0.0, 1.0))
    show(w, "fma(1, -0, 0)", math.fma(1.0, -0.0, 0.0))
    show(w, "fma(-1, 0, -0)", math.fma(-1.0, 0.0, -0.0))
    show(w, "fma(tiny, 0.5, 0)", math.fma(tiny, 0.5, 0.0))
    show(w, "fma(tiny, 0.5, -0)", math.fma(-tiny, 0.5, 0.0))
    show(w, "fma(tiny, 1.5, tiny)", math.fma(tiny, 1.5, tiny))
    show(w, "fma(1e-200, 1e-200, 1e-310)", math.fma(1e-200, 1e-200, 1e-310))
    _ = fmt.print(w, "% %\n", math.is_inf(-math.INF), math.is_inf(1e308))
    return 0
}
