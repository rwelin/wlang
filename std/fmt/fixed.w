// fixed.w: exact fixed-point decimal output of floats (`fixed`).
//
// x = m * 2^e exactly. The digits are q = round(x * 10^d) (ties to even),
// computed on an unsigned integer of 32-bit limbs: m * 10^d * 2^e for
// e >= 0 (at most 53 + 133 + 971 bits), or (m * 10^d) / 2^-e with the
// remainder deciding the rounding.

// An unsigned integer of up to 40 32-bit limbs, least significant first.
Nat :: struct {
    l: [40]u32
    n: int          // limbs in use; l[n-1] != 0, or n == 0 for zero
}

// b = b * k + c (k, c < 2^32)
nat_muladd :: fn(b: *Nat, k: u64, c: u64) {
    carry := c
    for i in 0..b.n {
        t := cast(u64, b.l[i]) * k + carry
        b.l[i] = truncate(u32, t)
        carry = t >> 32
    }
    if carry != 0 {
        b.l[b.n] = truncate(u32, carry)
        b.n += 1
    }
}

// b = b * 2^s
nat_shl :: fn(b: *Nat, s: int) {
    if b.n == 0 { return }
    words := s / 32
    bits := s % 32
    if bits > 0 {
        nat_muladd(b, cast(u64, 1) << bits, 0)
    }
    if words > 0 {
        i := b.n - 1
        while i >= 0 {
            b.l[i + words] = b.l[i]
            i -= 1
        }
        for k in 0..words { b.l[k] = 0 }
        b.n += words
    }
}

// Bit k of b.
nat_bit :: fn(b: *Nat, k: int) -> bool {
    if k < 0 || k / 32 >= b.n { return false }
    return (b.l[k / 32] >> (k % 32)) & 1 == 1
}

// Whether any bit of b below bit k is set.
nat_any_below :: fn(b: *Nat, k: int) -> bool {
    for i in 0..min(b.n, (k + 31) / 32) {
        v := b.l[i]
        if (i + 1) * 32 > k { v &= (cast(u32, 1) << (k - i * 32)) -% 1 }
        if v != 0 { return true }
    }
    return false
}

// b = b / 2^s (rounding down)
nat_shr :: fn(b: *Nat, s: int) {
    words := s / 32
    bits := s % 32
    if words >= b.n {
        b.n = 0
        return
    }
    for i in 0..b.n - words {
        lo := cast(u64, b.l[i + words]) >> bits
        hi: u64 = 0
        if bits > 0 && i + words + 1 < b.n { hi = (cast(u64, b.l[i + words + 1]) << (32 - bits)) & 0xFFFF_FFFF }
        b.l[i] = truncate(u32, lo | hi)
    }
    b.n -= words
    while b.n > 0 && b.l[b.n - 1] == 0 { b.n -= 1 }
}

// b = b / k, returning the remainder (0 < k < 2^32)
nat_divmod :: fn(b: *Nat, k: u64) -> u64 {
    r: u64 = 0
    i := b.n - 1
    while i >= 0 {
        t := (r << 32) | cast(u64, b.l[i])
        b.l[i] = truncate(u32, t / k)
        r = t % k
        i -= 1
    }
    while b.n > 0 && b.l[b.n - 1] == 0 { b.n -= 1 }
    return r
}

// b = b + 1
nat_inc :: fn(b: *Nat) {
    nat_muladd(b, 1, 1)
}

write_fixed :: fn(w: *Writer, f: Fixed) -> Error {
    x := f.x
    bits := bitcast(u64, x)
    exp := cast(int, (bits >> 52) & 0x7FF)
    if exp == 0x7FF { return write_float(w, x) }        // nan, inf, -inf
    m := bits & 0x000F_FFFF_FFFF_FFFF
    e := -1074
    if exp > 0 {
        m |= cast(u64, 1) << 52
        e = exp - 1075
    }
    q: Nat
    nat_muladd(&q, 1, m & 0xFFFF_FFFF)
    if m >> 32 != 0 {
        q.l[1] = truncate(u32, m >> 32)
        q.n = 2
    }
    for k in 0..f.digits { nat_muladd(&q, 10, 0) }
    if e >= 0 {
        nat_shl(&q, e)
    } else {
        k := -e
        half := nat_bit(&q, k - 1)
        below := nat_any_below(&q, k - 1)
        nat_shr(&q, k)
        if half && (below || nat_bit(&q, 0)) { nat_inc(&q) }
    }
    // the decimal digits of q, at least digits + 1 of them, last first
    buf: [400]u8
    n := 0
    while q.n > 0 || n < f.digits + 1 {
        r := nat_divmod(&q, 1_000_000_000)
        for k in 0..9 {
            buf[n] = truncate(u8, cast(u64, '0') + r % 10)
            r /= 10
            n += 1
        }
    }
    while n > f.digits + 1 && buf[n - 1] == '0' { n -= 1 }
    // reverse into out, with the sign and the point
    out: [404]u8
    o := 0
    if bits >> 63 == 1 {
        out[0] = '-'
        o = 1
    }
    i := n - 1
    while i >= 0 {
        if i == f.digits - 1 {
            out[o] = '.'
            o += 1
        }
        out[o] = buf[i]
        o += 1
        i -= 1
    }
    return io.write(w, out[..o])
}
