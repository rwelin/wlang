// The examples of std/math, shown in its reference (std/STYLE.md §11).
math :: import "std/math"

test "example: math" {
    assert(math.floor(-1.5) == -2.0 && math.round(2.5) == 3.0 && math.round_even(2.5) == 2.0)
    assert(math.sqrt(2.0) * math.sqrt(2.0) != 2.0)          // rounded twice
    assert(math.fma(math.sqrt(2.0), math.sqrt(2.0), -2.0) != 0.0)   // the rounding error
    assert(math.is_inf(math.INF) && math.is_nan(math.INF - math.INF))
}
