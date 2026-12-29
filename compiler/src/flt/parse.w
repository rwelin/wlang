// flt/parse.w: the value of a float literal, correctly rounded to its
// type (spec lex.float.round, expr.untyped.float_value).
//
// The literal is M * 10^E exactly.  Digits beyond the 800th significant one
// are replaced by one sticky digit 1 if any of them is nonzero (no midpoint
// between two f64 values needs more than 768 significant digits).  Values
// below 10^-324 round to 0 and values of at least 10^309 to infinity in
// both float types.  The value is the fraction N / D (N = M * 10^E, D = 1
// for E >= 0; N = M, D = 10^-E otherwise); for the binary exponent e of the
// result's last bit, q = floor(N / (D * 2^e)) is found by binary long
// division with e chosen so that q has exactly p bits (p = 53 or 24), or
// e = emin for subnormals; twice the remainder against the divisor decides
// the rounding (ties to even).  All arithmetic is exact, on 32-bit limbs.

mem :: import "std/mem"
str :: import "std/str"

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
pub float_literal :: fn(s: []u8, bits: int) -> (f64, bool) {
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

// Panics (failing the test) unless float_literal(s, bits) has the bits
// want (all ones: it overflows).
check_lit :: fn(a: *Allocator, s: string, bits: int, want: u64) {
    b, err := str.to_bytes(a, s)
    if err != ok { panic("out of memory") }
    defer mem.free_slice(a, b)
    x, fits := float_literal(b, bits)
    got: u64 = 0xFFFF_FFFF_FFFF_FFFF
    if fits { got = bitcast(u64, x) }
    if got != want { panic("float_literal(%, %): got bits %, want %", s, bits, got, want) }
}

test "float literals are correctly rounded" (sys: *System) {
    a := sys.alloc
    check_lit(a, "0.0", 64, 0)
    check_lit(a, "0_0.0_0e1_0", 64, 0)
    check_lit(a, "1_000.5", 64, bitcast(u64, 1000.5))
    check_lit(a, "0.1", 64, 0x3FB9_9999_9999_999A)
    check_lit(a, "1.7976931348623158e308", 64, 0x7FEF_FFFF_FFFF_FFFF)
    check_lit(a, "1.7976931348623159e308", 64, 0xFFFF_FFFF_FFFF_FFFF)
    check_lit(a, "1e309", 64, 0xFFFF_FFFF_FFFF_FFFF)
    check_lit(a, "4.9406564584124654e-324", 64, 1)
    check_lit(a, "2.4703282292062328e-324", 64, 1)
    check_lit(a, "2.4703282292062327e-324", 64, 0)
    check_lit(a, "1e-400", 64, 0)
    check_lit(a, "2.2250738585072014e-308", 64, 0x0010_0000_0000_0000)
    // f32 values as f64 bits
    check_lit(a, "3.4028235677973366e38", 32, 0x47EF_FFFF_E000_0000)
    check_lit(a, "3.4028235677973367e38", 32, 0xFFFF_FFFF_FFFF_FFFF)
    check_lit(a, "1.000000059604644775390625", 32, bitcast(u64, 1.0))
    check_lit(a, "1.0000000596046447753906250000001", 32, 0x3FF0_0000_2000_0000)
    check_lit(a, "1.4012984643248171e-45", 32, 0x36A0_0000_0000_0000)
    check_lit(a, "7.006492321624085e-46", 32, 0)
    check_lit(a, "0.1", 32, 0x3FB9_9999_A000_0000)
}
