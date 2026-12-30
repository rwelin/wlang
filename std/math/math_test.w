// The tests of std/math.

bits :: fn(x: f64) -> u64 { return bitcast(u64, x) }

test "rounding" {
    xs := [10]f64.{ 0.0, 0.5, 1.5, 2.5, -0.5, -1.5, 2.7, -2.7, 1e300, 4503599627370497.0 }
    fl := [10]f64.{ 0.0, 0.0, 1.0, 2.0, -1.0, -2.0, 2.0, -3.0, 1e300, 4503599627370497.0 }
    ce := [10]f64.{ 0.0, 1.0, 2.0, 3.0, -0.0, -1.0, 3.0, -2.0, 1e300, 4503599627370497.0 }
    tr := [10]f64.{ 0.0, 0.0, 1.0, 2.0, -0.0, -1.0, 2.0, -2.0, 1e300, 4503599627370497.0 }
    ro := [10]f64.{ 0.0, 1.0, 2.0, 3.0, -1.0, -2.0, 3.0, -3.0, 1e300, 4503599627370497.0 }
    re := [10]f64.{ 0.0, 0.0, 2.0, 2.0, -0.0, -2.0, 3.0, -3.0, 1e300, 4503599627370497.0 }
    for x, i in xs {
        assert(bits(floor(x)) == bits(fl[i]))
        assert(bits(ceil(x)) == bits(ce[i]))
        assert(bits(trunc(x)) == bits(tr[i]))
        assert(bits(round(x)) == bits(ro[i]))
        assert(bits(round_even(x)) == bits(re[i]))
    }
    assert(bits(floor(-0.0)) == bits(-0.0) && bits(ceil(-0.25)) == bits(-0.0))
    assert(bits(round(-0.25)) == bits(-0.0) && bits(round_even(-0.25)) == bits(-0.0))
    assert(round(0.49999999999999994) == 0.0)
    assert(is_inf(floor(INF)) && is_nan(trunc(INF - INF)))
}

test "sqrt" {
    assert(sqrt(4.0) == 2.0 && sqrt(2.0) == 1.4142135623730951 && sqrt(1e-310) == 9.9999999999999857e-156)
    assert(bits(sqrt(-0.0)) == bits(-0.0) && is_nan(sqrt(-1.0)) && sqrt(INF) == INF)
    assert(sqrt(bitcast(f64, cast(u64, 1))) == 2.2227587494850775e-162)
    assert(sqrt(1.7976931348623157e308) == 1.3407807929942596e154)
    for i in 1..1000 {
        x := cast(f64, i)
        r := sqrt(x * x)
        assert(r == x)
    }
}

test "fma" {
    assert(fma(2.0, 3.0, 4.0) == 10.0)
    // 0.1 * 10 - 1 is 2^-54 exactly as one operation (5.551115123125783e-17)
    assert(fma(0.1, 10.0, -1.0) == 5.551115123125783e-17)
    assert(bits(fma(1.0, -0.0, 0.0)) == bits(0.0) && bits(fma(-1.0, 0.0, -0.0)) == bits(-0.0))
    assert(fma(1e308, 10.0, -INF) == -INF && is_nan(fma(INF, 0.0, 1.0)))
    assert(fma(1e308, 10.0, 0.0) == INF)
    // (1 + 2^-52)^2 - (1 + 2^-51) is 2^-104, which the rounded product loses
    x := 1.0000000000000002
    assert(fma(x, x, -1.0000000000000004) == 4.9303806576313238e-32 && x * x - 1.0000000000000004 == 0.0)
    assert(fma(3.0000000000000004, 0.33333333333333331, -1.0) == 9.2518585385429703e-17)
}
