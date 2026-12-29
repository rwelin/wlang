// std/rt/flt.w: exact float formatting (trap.format.float, fmt.write_float),
// copied from compiler/src/flt (format.w and parse.w, without their tests).

// flt/format.w: the shortest round-trip decimal form of a float (spec
// trap.format.float; also fmt.write_float through the fmt_f64 intrinsic).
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
format_float :: fn(x: f64, bits: int, out: []u8) -> int {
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



// An unsigned integer of up to 160 32-bit limbs (5120 bits; at most about
// 3900 are needed).
Big :: struct {
    n: int              // limbs in use; l[n-1] != 0 unless n == 0
    l: [160]u64         // little-endian 32-bit limbs
}

// b = b * mul + add (mul, add < 2^32)
big_muladd :: fn(b: *Big, mul: u64, add: u64) {
    carry := add
    for i in 0..b.n {
        t := b.l[i] * mul + carry
        b.l[i] = t & 0xFFFF_FFFF
        carry = t >> 32
    }
    while carry != 0 {
        b.l[b.n] = carry & 0xFFFF_FFFF
        b.n += 1
        carry >>= 32
    }
}

big_trim :: fn(b: *Big) {
    while b.n > 0 && b.l[b.n - 1] == 0 { b.n -= 1 }
}

// b *= 10^k (k >= 0)
big_pow10 :: fn(b: *Big, k: int) {
    r := k
    while r >= 9 {
        big_muladd(b, 1_000_000_000, 0)
        r -= 9
    }
    if r > 0 { big_muladd(b, pow10_small(r), 0) }
}

pow10_small :: fn(k: int) -> u64 {
    p: u64 = 1
    j := 0
    while j < k {
        p *= 10
        j += 1
    }
    return p
}

// b *= 2^s (s >= 0)
big_shl :: fn(b: *Big, s: int) {
    if b.n == 0 { return }
    w := s / 32
    r := s % 32
    if r != 0 {
        carry: u64 = 0
        for i in 0..b.n {
            t := (b.l[i] << r) | carry
            b.l[i] = t & 0xFFFF_FFFF
            carry = t >> 32
        }
        if carry != 0 {
            b.l[b.n] = carry
            b.n += 1
        }
    }
    if w != 0 {
        i := b.n - 1
        while i >= 0 {
            b.l[i + w] = b.l[i]
            i -= 1
        }
        for j in 0..w { b.l[j] = 0 }
        b.n += w
    }
}

// b /= 2 (rounding down)
big_shr1 :: fn(b: *Big) {
    for i in 0..b.n {
        hi: u64 = 0
        if i + 1 < b.n { hi = (b.l[i + 1] & 1) << 31 }
        b.l[i] = (b.l[i] >> 1) | hi
    }
    big_trim(b)
}

big_cmp :: fn(a: *Big, b: *Big) -> int {
    if a.n != b.n {
        if a.n < b.n { return -1 }
        return 1
    }
    i := a.n - 1
    while i >= 0 {
        if a.l[i] != b.l[i] {
            if a.l[i] < b.l[i] { return -1 }
            return 1
        }
        i -= 1
    }
    return 0
}

// a -= b (a >= b)
big_sub :: fn(a: *Big, b: *Big) {
    borrow: u64 = 0
    for i in 0..a.n {
        bi := borrow
        if i < b.n { bi += b.l[i] }
        if a.l[i] >= bi {
            a.l[i] -= bi
            borrow = 0
        } else {
            a.l[i] = a.l[i] + 0x1_0000_0000 - bi
            borrow = 1
        }
    }
    big_trim(a)
}

big_bits :: fn(b: *Big) -> int {
    if b.n == 0 { return 0 }
    k := 0
    top := b.l[b.n - 1]
    while top != 0 {
        k += 1
        top >>= 1
    }
    return (b.n - 1) * 32 + k
}

// 2^k as an f64, for -1022 <= k <= 1023
pow2 :: fn(k: int) -> f64 {
    return bitcast(f64, cast(u64, k + 1023) << 52)
}

// q * 2^e, exactly (the caller guarantees that it is representable)
scale2 :: fn(q: u64, e: int) -> f64 {
    x := cast(f64, q)
    if e >= -1022 { return x * pow2(e) }
    return x * pow2(e + 200) * pow2(-200)
}

// The well-formed FLOAT literal s (digits, '_', '.', an optional exponent;
// spec §2.9) correctly rounded to the float type with `bits` 32 or 64:
// (value, true), or (0.0, false) if it rounds to an infinity.  An f32 value
// is returned as the f64 with the same value.
float_literal :: fn(s: []u8, bits: int) -> (f64, bool) {
    p := 53
    emin := -1074
    emax := 1024
    if bits == 32 {
        p = 24
        emin = -149
        emax = 128
    }
    nb: Big
    db: Big
    ab: Big
    bb: Big
    tb: Big
    big_e := 0          // the decimal exponent E
    nd := 0             // significant digits so far
    sticky := false
    dot := false
    // digits not yet in nb: up to 9 in chunk, and before them `zeros`
    // zeros (multiplied in only if a nonzero digit follows)
    chunk: u64 = 0
    chunkn := 0
    zeros := 0
    i := 0
    n := len(s)
    while i < n {
        ch := s[i]
        if ch == '_' {
            i += 1
            continue
        }
        if ch == '.' {
            dot = true
            i += 1
            continue
        }
        if ch < '0' || ch > '9' { break }
        i += 1
        if nd == 0 && ch == '0' {
            if dot { big_e -= 1 }
            continue
        }
        if nd < 800 {
            if ch == '0' {
                zeros += 1
            } else {
                while zeros > 0 {
                    chunk *= 10
                    chunkn += 1
                    if chunkn == 9 {
                        big_muladd(&nb, 1_000_000_000, chunk)
                        chunk = 0
                        chunkn = 0
                    }
                    zeros -= 1
                }
                chunk = chunk * 10 + cast(u64, ch - '0')
                chunkn += 1
                if chunkn == 9 {
                    big_muladd(&nb, 1_000_000_000, chunk)
                    chunk = 0
                    chunkn = 0
                }
            }
            nd += 1
            if dot { big_e -= 1 }
        } else {
            if ch != '0' { sticky = true }
            if !dot { big_e += 1 }
        }
    }
    if i < n && (s[i] == 'e' || s[i] == 'E') {
        i += 1
        neg := false
        if i < n && (s[i] == '+' || s[i] == '-') {
            neg = s[i] == '-'
            i += 1
        }
        x := 0
        while i < n {
            if s[i] != '_' && x < 100000 { x = x * 10 + cast(int, s[i] - '0') }
            i += 1
        }
        if neg { x = -x }
        big_e += x
    }
    if nd == 0 { return 0.0, true }
    if chunkn > 0 { big_muladd(&nb, pow10_small(chunkn), chunk) }
    if sticky {
        big_pow10(&nb, zeros)
        big_muladd(&nb, 10, 1)
        nd += 1
        big_e -= 1
    } else {
        nd -= zeros
        big_e += zeros
    }
    // 10^(nd+E-1) <= value < 10^(nd+E)
    if nd + big_e > 309 { return 0.0, false }
    if nd + big_e < -324 { return 0.0, true }
    db.n = 1
    db.l[0] = 1
    if big_e >= 0 {
        big_pow10(&nb, big_e)
    } else {
        big_pow10(&db, -big_e)
    }
    // N/D is in [2^(bn-bd-1), 2^(bn-bd+1)), so q has p or p + 1 bits
    e := big_bits(&nb) - big_bits(&db) - p
    while true {
        ee := e
        if ee < emin { ee = emin }
        ab = nb
        bb = db
        if ee >= 0 {
            big_shl(&bb, ee)
        } else {
            big_shl(&ab, -ee)
        }
        // q = floor(A / B) < 2^(p+2), A = A mod B
        tb = bb
        big_shl(&tb, p + 1)
        q: u64 = 0
        top := -1
        k := p + 1
        while k >= 0 {
            if big_cmp(&ab, &tb) >= 0 {
                big_sub(&ab, &tb)
                if top < 0 { top = k }
                q |= cast(u64, 1) << k
            }
            big_shr1(&tb)
            k -= 1
        }
        if ee == e && top >= p {
            e += 1
            continue
        }
        if ee == e && top < p - 1 {
            e -= 1
            continue
        }
        big_shl(&ab, 1)
        c := big_cmp(&ab, &bb)
        if c > 0 || (c == 0 && (q & 1) == 1) {
            q += 1
            if q == cast(u64, 1) << p {
                q = cast(u64, 1) << (p - 1)
                ee += 1
            }
        }
        // q < 2^p, and q >= 2^(p-1) unless ee == emin: the value is at
        // least 2^emax iff ee + p - 1 >= emax
        if ee + p > emax { return 0.0, false }
        return scale2(q, ee), true
    }
    return 0.0, true
}

