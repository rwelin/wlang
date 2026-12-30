// std/rt/flt: exact conversions between floats and decimal text, the one
// implementation used by the compiler (float literals, constant folding,
// the interpreter's trap reports), the native runtime std/rt (trap
// reports) and fmt.write_float. Internal: not part of the std API (spec
// §18).
//
// format.w: the shortest round-trip decimal form of a float (spec
// trap.format.float, std.fmt.write_float).
//
// The exact decimal expansion of the value is computed with base-10^9
// limbs (a binary float has a finite one: m * 2^e = m * 5^-e / 10^-e);
// for n = 1, 2, … 17 it is rounded to n significant digits (ties to even)
// and the first candidate that reads back (`float_literal`) as the same
// value is used.

Dec :: struct {
    n:  int             // limbs in use
    l:  [130]u64        // little-endian base-10^9 limbs (up to 1170 digits)
}

dec_mul :: fn(d: *Dec, k: u64) {
    carry: u64 = 0
    for i in 0..d.n {
        t := d.l[i] * k + carry
        d.l[i] = t % 1_000_000_000
        carry = t / 1_000_000_000
    }
    while carry > 0 {
        d.l[d.n] = carry % 1_000_000_000
        carry /= 1_000_000_000
        d.n += 1
    }
}

// The decimal digits of d (most significant first) into out; returns the count.
dec_digits :: fn(d: *Dec, out: []u8) -> int {
    if d.n == 0 {
        out[0] = '0'
        return 1
    }
    k := 0
    i := d.n - 1
    top := d.l[i]
    tmp: [9]u8
    t := 0
    while top > 0 {
        tmp[t] = truncate(u8, top % 10) + '0'
        top /= 10
        t += 1
    }
    while t > 0 {
        t -= 1
        out[k] = tmp[t]
        k += 1
    }
    i -= 1
    while i >= 0 {
        x := d.l[i]
        j := 8
        while j >= 0 {
            out[k + j] = truncate(u8, x % 10) + '0'
            x /= 10
            j -= 1
        }
        k += 9
        i -= 1
    }
    return k
}

// Writes x per trap.format.float (bits 32 or 64: the float's width; an
// f32 value is passed as the f64 of the same value) into out (at least 32
// bytes); returns the length.
pub format :: fn(x: f64, bits: int, out: []u8) -> int {
    if x != x { return put_str(out, 0, "nan") }
    u := bitcast(u64, x)
    neg := u >> 63 != 0
    k := 0
    if neg {
        out[0] = '-'
        k = 1
    }
    ax := x
    if neg { ax = -x }
    if ax == 1.0 / 0.0 { return put_str(out, k, "inf") }
    if ax == 0.0 {
        return put_str(out, k, "0.0")
    }
    // exact decimal digits: value = D * 10^-s
    au := bitcast(u64, ax)
    ex := cast(int, (au >> 52) & 0x7FF)
    m := au & 0xF_FFFF_FFFF_FFFF
    e := 0
    if ex == 0 {
        e = -1074
    } else {
        m |= 0x10_0000_0000_0000
        e = ex - 1075
    }
    d: Dec
    d.n = 0
    // m < 2^53
    d.l[0] = m % 1_000_000_000
    d.l[1] = (m / 1_000_000_000) % 1_000_000_000
    d.l[2] = m / 1_000_000_000_000_000_000
    d.n = 3
    while d.n > 0 && d.l[d.n - 1] == 0 { d.n -= 1 }
    s := 0          // decimal scale: value = D / 10^s
    if e >= 0 {
        i := 0
        while i < e {
            step := e - i
            if step > 29 { step = 29 }
            dec_mul(&d, cast(u64, 1) << cast(u64, step))
            i += step
        }
    } else {
        i := 0
        while i < -e {
            step := -e - i
            if step > 12 { step = 12 }
            p: u64 = 1
            for j in 0..step { p *= 5 }
            dec_mul(&d, p)
            i += step
        }
        s = -e
    }
    digs: [1200]u8
    nd := dec_digits(&d, digs[..])
    // the value is 0.d1d2… * 10^(nd - s); the scientific exponent is nd - s - 1
    exp10 := nd - s - 1
    cand: [24]u8
    txt: [40]u8
    for n in 1..18 {
        // round to n digits, ties to even
        cnt := n
        if cnt > nd { cnt = nd }
        for i in 0..cnt { cand[i] = digs[i] }
        e10 := exp10
        if nd > n {
            up := false
            if digs[n] > '5' {
                up = true
            } else if digs[n] == '5' {
                rest := false
                for i in n + 1..nd {
                    if digs[i] != '0' {
                        rest = true
                        break
                    }
                }
                up = rest || (cand[n - 1] - '0') % 2 == 1
            }
            if up {
                i := n - 1
                while i >= 0 && cand[i] == '9' {
                    cand[i] = '0'
                    i -= 1
                }
                if i < 0 {
                    // 99… rounds to 100…
                    cand[0] = '1'
                    for j in 1..n { cand[j] = '0' }
                    e10 += 1
                } else {
                    cand[i] += 1
                }
            }
        }
        // read back: "d.ddd e E"
        t := 0
        txt[t] = cand[0]
        t += 1
        txt[t] = '.'
        t += 1
        if cnt == 1 {
            txt[t] = '0'
            t += 1
        }
        for i in 1..cnt {
            txt[t] = cand[i]
            t += 1
        }
        txt[t] = 'e'
        t += 1
        t = put_int(txt[..], t, e10)
        y, fits := float_literal(txt[..t], bits)
        if fits && y == ax {
            // trailing zeros removed
            nn := cnt
            while nn > 1 && cand[nn - 1] == '0' { nn -= 1 }
            return layout(out, k, cand[..nn], e10)
        }
    }
    return put_str(out, k, "?")
}

// d1.d2…dn × 10^e in positional or exponent notation.
layout :: fn(out: []u8, k0: int, dg: []u8, e: int) -> int {
    k := k0
    n := len(dg)
    if e >= -5 && e < 17 {
        if e < 0 {
            out[k] = '0'
            out[k + 1] = '.'
            k += 2
            for i in 0..-e - 1 {
                out[k] = '0'
                k += 1
            }
            for i in 0..n {
                out[k] = dg[i]
                k += 1
            }
            return k
        }
        // e+1 digits before the point
        for i in 0..e + 1 {
            if i < n { out[k] = dg[i] } else { out[k] = '0' }
            k += 1
        }
        out[k] = '.'
        k += 1
        if n > e + 1 {
            for i in e + 1..n {
                out[k] = dg[i]
                k += 1
            }
        } else {
            out[k] = '0'
            k += 1
        }
        return k
    }
    out[k] = dg[0]
    out[k + 1] = '.'
    k += 2
    if n == 1 {
        out[k] = '0'
        k += 1
    }
    for i in 1..n {
        out[k] = dg[i]
        k += 1
    }
    out[k] = 'e'
    k += 1
    ee := e
    if ee < 0 {
        out[k] = '-'
        ee = -ee
    } else {
        out[k] = '+'
    }
    k += 1
    if ee < 10 {
        out[k] = '0'
        k += 1
    }
    return put_int(out, k, ee)
}

put_str :: fn(out: []u8, k: int, s: string) -> int {
    for i in 0..len(s) { out[k + i] = s[i] }
    return k + len(s)
}

put_int :: fn(out: []u8, k0: int, v: int) -> int {
    k := k0
    x := v
    if x < 0 {
        out[k] = '-'
        k += 1
        x = -x
    }
    tmp: [20]u8
    t := 0
    while true {
        tmp[t] = truncate(u8, x % 10) + '0'
        x /= 10
        t += 1
        if x == 0 { break }
    }
    while t > 0 {
        t -= 1
        out[k] = tmp[t]
        k += 1
    }
    return k
}

check_fmt :: fn(x: f64, bits: int, want: string) {
    buf: [40]u8
    n := format(x, bits, buf[..])
    ok_ := n == len(want)
    if ok_ {
        for i in 0..n {
            if buf[i] != want[i] { ok_ = false }
        }
    }
    if !ok_ { panic("format: wrong result, want %", want) }
}

test "shortest round-trip format" {
    check_fmt(1.5, 64, "1.5")
    check_fmt(100.0, 64, "100.0")
    check_fmt(0.001, 64, "0.001")
    check_fmt(-0.0, 64, "-0.0")
    check_fmt(1.0e20, 64, "1.0e+20")
    check_fmt(2.5e-07, 64, "2.5e-07")
    check_fmt(0.1, 64, "0.1")
    check_fmt(0.1 + 0.2, 64, "0.30000000000000004")
    check_fmt(1.0e16, 64, "10000000000000000.0")
    check_fmt(1.0e17, 64, "1.0e+17")
    check_fmt(0.00001, 64, "0.00001")
    check_fmt(0.000001, 64, "1.0e-06")
    check_fmt(5.0e-324, 64, "5.0e-324")
    check_fmt(1.7976931348623157e308, 64, "1.7976931348623157e+308")
    check_fmt(cast(f64, cast(f32, 0.1)), 32, "0.1")
    check_fmt(123456789.0, 64, "123456789.0")
}
