// std/math: exact f64 operations (spec §18.9, std.math.api, std.math.exact).
// Every result is the IEEE 754 one: sqrt and fma are correctly rounded
// (fma with a single rounding), the rounding functions are exact. They are
// written in W, so compile-time evaluation, the interpreters and every
// target give the same bits (NaN payloads aside, type.float.ieee); a
// backend may implement a call as one instruction with the same results.

SIGN : u64 : 0x8000_0000_0000_0000
EXP  : u64 : 0x7FF0_0000_0000_0000
FRAC : u64 : 0x000F_FFFF_FFFF_FFFF
ONE  : u64 : 0x0010_0000_0000_0000      // the implicit bit

pub INF :: 1.0 / 0.0                // +infinity

// True iff x is a NaN.
pub is_nan :: fn(x: f64) -> bool { return x != x }

// True iff x is +inf or -inf.
pub is_inf :: fn(x: f64) -> bool { return bitcast(u64, x) & ~SIGN == EXP }

// The magnitude of x with the sign of y (also for zeros, infinities and NaNs).
pub copysign :: fn(x: f64, y: f64) -> f64 {
    return bitcast(f64, bitcast(u64, x) & ~SIGN | bitcast(u64, y) & SIGN)
}

// The largest integer <= x.
pub floor :: fn(x: f64) -> f64 {
    t := trunc(x)
    if t > x { return t - 1.0 }
    return t
}

// The smallest integer >= x.
pub ceil :: fn(x: f64) -> f64 {
    t := trunc(x)
    if t < x { return t + 1.0 }
    return t
}

// x rounded toward zero to an integer.
pub trunc :: fn(x: f64) -> f64 {
    b := bitcast(u64, x)
    e := cast(int, b >> 52 & 0x7FF) - 1023
    if e >= 52 { return x }                       // integral, inf or NaN
    if e < 0 { return bitcast(f64, b & SIGN) }    // |x| < 1: a signed zero
    return bitcast(f64, b & ~(FRAC >> e))
}

// x rounded to the nearest integer, halfway cases away from zero.
pub round :: fn(x: f64) -> f64 {
    t := trunc(x)
    d := x - t                                    // exact
    if d >= 0.5 { return t + 1.0 }
    if d <= -0.5 { return t - 1.0 }
    return t
}

// x rounded to the nearest integer, halfway cases to even (IEEE
// roundToIntegralTiesToEven).
pub round_even :: fn(x: f64) -> f64 {
    b := bitcast(u64, x)
    if b >> 52 & 0x7FF >= 1075 { return x }      // |x| >= 2^52: integral, inf or NaN
    big := 4503599627370496.0                     // 2^52
    a := bitcast(f64, b & ~SIGN)
    r := a + big - big                            // rounds to an integer in the current mode
    return copysign(r, x)
}

// The square root of x, correctly rounded: sqrt(-0.0) is -0.0, the
// root of a negative number is a NaN, sqrt(inf) is inf.
pub sqrt :: fn(x: f64) -> f64 {
    b := bitcast(u64, x)
    if x != x || x == 0.0 { return x }
    if b & SIGN != 0 { return (x - x) / (x - x) }    // a NaN
    if b == EXP { return x }
    e := cast(int, b >> 52) - 1023
    m := b & FRAC
    if e == -1023 {                                // subnormal: normalise
        e = -1022
        while m & ONE == 0 { m <<= 1; e -= 1 }
    } else {
        m |= ONE
    }
    if e & 1 != 0 { m <<= 1; e -= 1 }
    // q = floor(sqrt(m * 2^54)), 54 bits (53 and a round bit), digit by digit
    q: u64 = 0
    rem: u64 = 0
    i := 53
    while i >= 0 {
        pair: u64 = 0
        if 2 * i >= 54 { pair = m >> (2 * i - 54) & 3 }
        rem = rem << 2 | pair
        t := q << 2 | 1
        if rem >= t {
            rem -= t
            q = q << 1 | 1
        } else {
            q <<= 1
        }
        i -= 1
    }
    mant := q >> 1
    if q & 1 != 0 && (rem != 0 || mant & 1 != 0) { mant += 1 }
    return bitcast(f64, cast(u64, e / 2 + 1022) << 52 + mant)
}

// x * y + z computed exactly and rounded once.
pub fma :: fn(x: f64, y: f64, z: f64) -> f64 {
    bx := bitcast(u64, x)
    by := bitcast(u64, y)
    bz := bitcast(u64, z)
    if finite(bx) && finite(by) && !finite(bz) { return z }   // x * y might overflow on its own
    if !finite(bx) || !finite(by) || x == 0.0 || y == 0.0 {
        return x * y + z                           // no rounding of an exact product involved
    }
    if z == 0.0 { return x * y }                   // the product is not zero: one rounding
    mx, ex := unpack(bx)
    my, ey := unpack(by)
    mz, ez := unpack(bz)
    neg_p := (bx ^ by) & SIGN != 0
    neg_z := bz & SIGN != 0
    // the product, normalised so that its top bit is bit 125
    p := mul64(mx, my)
    ep := ex + ey
    sp := 125 - top(p)
    p = shl(p, sp)
    ep -= sp
    c := U128.{ lo = mz }
    sc := 125 - top(c)
    c = shl(c, sc)
    ez -= sc
    e := ep
    if ep >= ez {
        c = shr_jam(c, ep - ez)
    } else {
        p = shr_jam(p, ez - ep)
        e = ez
    }
    neg := neg_p
    s := U128.{}
    if neg_p == neg_z {
        s = add(p, c)
    } else if less(p, c) {
        s = sub(c, p)
        neg = neg_z
    } else {
        s = sub(p, c)
    }
    if s.hi == 0 && s.lo == 0 { return 0.0 }       // exact cancellation: +0
    // value = s * 2^e; the result's lowest bit has weight 2^lsb
    t := top(s)
    lsb := max(e + t - 52, -1074)
    if lsb + 1074 >= 2046 { return bitcast(f64, EXP | sign_bit(neg)) }      // overflow
    mant: u64 = 0
    k := lsb - e                                  // the bits of s below the result's lowest bit
    if k <= 0 {
        mant = shl(s, -k).lo
    } else {
        mant = shr(s, k).lo
        round := shr(s, k - 1).lo & 1 != 0
        sticky := shr_sticky(s, k - 1)
        if round && (sticky || mant & 1 != 0) { mant += 1 }
    }
    bits := cast(u64, lsb + 1074) << 52 + mant
    if bits >= EXP { bits = EXP }                 // rounded up to infinity
    return bitcast(f64, bits | sign_bit(neg))
}

finite :: fn(b: u64) -> bool { return b & EXP != EXP }

sign_bit :: fn(neg: bool) -> u64 {
    if neg { return SIGN }
    return 0
}

// The integer significand and exponent of a finite non-zero |x|: x = m * 2^e.
unpack :: fn(b: u64) -> (m: u64, e: int) {
    be := cast(int, b >> 52 & 0x7FF)
    if be == 0 { return b & FRAC, -1074 }
    return b & FRAC | ONE, be - 1075
}

U128 :: struct { hi: u64; lo: u64 }

mul64 :: fn(a: u64, b: u64) -> U128 {
    a0 := a & 0xFFFF_FFFF
    a1 := a >> 32
    b0 := b & 0xFFFF_FFFF
    b1 := b >> 32
    p00 := a0 * b0
    p01 := a0 * b1
    p10 := a1 * b0
    p11 := a1 * b1
    mid := (p00 >> 32) + (p01 & 0xFFFF_FFFF) + (p10 & 0xFFFF_FFFF)
    lo := p00 & 0xFFFF_FFFF | mid << 32
    hi := p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32)
    return U128.{ hi = hi, lo = lo }
}

// The index of the highest one bit of a non-zero v.
top :: fn(v: U128) -> int {
    if v.hi != 0 { return 127 - clz(v.hi) }
    return 63 - clz(v.lo)
}

clz :: fn(x: u64) -> int {
    n := 0
    v := x
    if v & 0xFFFF_FFFF_0000_0000 == 0 { n += 32; v <<= 32 }
    if v & 0xFFFF_0000_0000_0000 == 0 { n += 16; v <<= 16 }
    if v & 0xFF00_0000_0000_0000 == 0 { n += 8; v <<= 8 }
    if v & 0xF000_0000_0000_0000 == 0 { n += 4; v <<= 4 }
    if v & 0xC000_0000_0000_0000 == 0 { n += 2; v <<= 2 }
    if v & 0x8000_0000_0000_0000 == 0 { n += 1 }
    return n
}

shl :: fn(v: U128, k: int) -> U128 {
    if k == 0 { return v }
    if k >= 64 { return U128.{ hi = v.lo << (k - 64) } }
    return U128.{ hi = v.hi << k | v.lo >> (64 - k), lo = v.lo << k }
}

shr :: fn(v: U128, k: int) -> U128 {
    if k == 0 { return v }
    if k < 64 { return U128.{ hi = v.hi >> k, lo = v.lo >> k | v.hi << (64 - k) } }
    if k < 128 { return U128.{ lo = v.hi >> (k - 64) } }
    return U128.{}
}

// v >> k with every bit shifted out ORed into bit 0 ("jamming").
shr_jam :: fn(v: U128, k: int) -> U128 {
    r := shr(v, k)
    if shr_sticky(v, k) { r.lo |= 1 }
    return r
}

// True iff any of the lowest k bits of v is set.
shr_sticky :: fn(v: U128, k: int) -> bool {
    if k >= 128 { return v.hi != 0 || v.lo != 0 }
    if k >= 64 {
        if v.lo != 0 { return true }
        if k == 64 { return false }
        return v.hi << (128 - k) != 0
    }
    if k == 0 { return false }
    return v.lo << (64 - k) != 0
}

add :: fn(a: U128, b: U128) -> U128 {
    lo := a.lo +% b.lo
    carry: u64 = 0
    if lo < a.lo { carry = 1 }
    return U128.{ hi = a.hi + b.hi + carry, lo = lo }
}

sub :: fn(a: U128, b: U128) -> U128 {
    borrow: u64 = 0
    if a.lo < b.lo { borrow = 1 }
    return U128.{ hi = a.hi - b.hi - borrow, lo = a.lo -% b.lo }
}

less :: fn(a: U128, b: U128) -> bool {
    return a.hi < b.hi || a.hi == b.hi && a.lo < b.lo
}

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
