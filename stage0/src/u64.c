/* u64.c - see u64.h.  Every intermediate fits in 32 bits or is masked, so
 * the code is correct whatever the width of unsigned long. */
#include <limits.h>
#include "u64.h"

const U64 U64_ZERO = { 0, 0 };
const U64 U64_ONE = { 0, 1 };
const U64 U64_MAX = { U64_M32, U64_M32 };
const U64 I64_MIN = { 0x80000000UL, 0 };
const U64 I64_MAX = { 0x7FFFFFFFUL, U64_M32 };

#define SIGN(a) (((a).hi >> 31) & 1)

U64 u64_make(unsigned long hi, unsigned long lo)
{
    U64 r;
    r.hi = hi & U64_M32;
    r.lo = lo & U64_M32;
    return r;
}

U64 u64_from_ul(unsigned long v)
{
    U64 r;
    r.lo = v & U64_M32;
    r.hi = ((v >> 16) >> 16) & U64_M32;  /* two shifts: no UB if long is 32 bits */
    return r;
}

U64 i64_from_l(long v)
{
    if (v >= 0)
        return u64_from_ul((unsigned long)v);
    /* -(v+1) is representable and non-negative; ~x == -(x+1) */
    return u64_not(u64_from_ul((unsigned long)(-(v + 1))));
}

unsigned long u64_to_ul(U64 a)
{
    return ((a.hi << 16) << 16) | a.lo;
}

int u64_fits_ul(U64 a)
{
    return a.hi <= ((ULONG_MAX >> 16) >> 16);
}

int u64_is_zero(U64 a)
{
    return a.hi == 0 && a.lo == 0;
}

int u64_eq(U64 a, U64 b)
{
    return a.hi == b.hi && a.lo == b.lo;
}

int u64_cmp(U64 a, U64 b)
{
    if (a.hi != b.hi)
        return a.hi < b.hi ? -1 : 1;
    if (a.lo != b.lo)
        return a.lo < b.lo ? -1 : 1;
    return 0;
}

int i64_cmp(U64 a, U64 b)
{
    int sa = (int)SIGN(a), sb = (int)SIGN(b);
    if (sa != sb)
        return sa ? -1 : 1;
    return u64_cmp(a, b);  /* same sign: unsigned order agrees */
}

int i64_is_neg(U64 a)
{
    return (int)SIGN(a);
}

/* 32-bit add with carry out. */
static unsigned long add32(unsigned long a, unsigned long b, unsigned long *carry)
{
    unsigned long s = (a + b) & U64_M32;
    *carry = s < a;
    return s;
}

/* Full 32x32 -> 64 product using 16-bit pieces (every partial < 2^32). */
static void mul32(unsigned long a, unsigned long b, unsigned long *hi, unsigned long *lo)
{
    unsigned long a0 = a & 0xFFFFUL, a1 = (a >> 16) & 0xFFFFUL;
    unsigned long b0 = b & 0xFFFFUL, b1 = (b >> 16) & 0xFFFFUL;
    unsigned long p00 = a0 * b0, p01 = a0 * b1, p10 = a1 * b0, p11 = a1 * b1;
    unsigned long mid = (p00 >> 16) + (p01 & 0xFFFFUL) + (p10 & 0xFFFFUL);
    *lo = (((mid & 0xFFFFUL) << 16) | (p00 & 0xFFFFUL)) & U64_M32;
    *hi = (p11 + (p01 >> 16) + (p10 >> 16) + (mid >> 16)) & U64_M32;
}

U64 u64_add(U64 a, U64 b)
{
    U64 r;
    u64_add_ovf(a, b, &r);
    return r;
}

U64 u64_sub(U64 a, U64 b)
{
    U64 r;
    u64_sub_ovf(a, b, &r);
    return r;
}

U64 u64_mul(U64 a, U64 b)
{
    U64 r;
    u64_mul_ovf(a, b, &r);
    return r;
}

U64 i64_neg(U64 a)
{
    return u64_sub(U64_ZERO, a);
}

int u64_add_ovf(U64 a, U64 b, U64 *r)
{
    unsigned long c1, c2, c3;
    r->lo = add32(a.lo, b.lo, &c1);
    r->hi = add32(a.hi, b.hi, &c2);
    r->hi = add32(r->hi, c1, &c3);
    return (int)(c2 | c3);
}

int u64_sub_ovf(U64 a, U64 b, U64 *r)
{
    unsigned long borrow = a.lo < b.lo;
    int ovf = a.hi < b.hi || (a.hi == b.hi && borrow);
    r->lo = (a.lo - b.lo) & U64_M32;
    r->hi = (a.hi - b.hi - borrow) & U64_M32;
    return ovf;
}

int u64_mul_ovf(U64 a, U64 b, U64 *r)
{
    unsigned long h, l, h1, l1, h2, l2, c1, c2;
    int ovf = a.hi != 0 && b.hi != 0;
    mul32(a.lo, b.lo, &h, &l);
    mul32(a.hi, b.lo, &h1, &l1);
    mul32(a.lo, b.hi, &h2, &l2);
    if (h1 || h2)
        ovf = 1;
    h = add32(h, l1, &c1);
    h = add32(h, l2, &c2);
    if (c1 || c2)
        ovf = 1;
    r->hi = h;
    r->lo = l;
    return ovf;
}

int i64_add_ovf(U64 a, U64 b, U64 *r)
{
    *r = u64_add(a, b);
    return SIGN(a) == SIGN(b) && SIGN(*r) != SIGN(a);
}

int i64_sub_ovf(U64 a, U64 b, U64 *r)
{
    *r = u64_sub(a, b);
    return SIGN(a) != SIGN(b) && SIGN(*r) != SIGN(a);
}

int i64_neg_ovf(U64 a, U64 *r)
{
    *r = i64_neg(a);
    return u64_eq(a, I64_MIN);
}

static U64 abs_u(U64 a)
{
    return SIGN(a) ? i64_neg(a) : a;
}

int i64_mul_ovf(U64 a, U64 b, U64 *r)
{
    int neg = (int)(SIGN(a) ^ SIGN(b));
    U64 m;
    int ovf = u64_mul_ovf(abs_u(a), abs_u(b), &m);
    *r = neg ? i64_neg(m) : m;
    if (ovf)
        return 1;
    if (neg)
        return u64_cmp(m, I64_MIN) > 0;  /* magnitude may be 2^63 */
    return SIGN(m) != 0;                 /* magnitude must be < 2^63 */
}

/* Divides a by a small divisor d (1..65536); returns quotient, stores rem. */
static U64 div_small(U64 a, unsigned long d, unsigned long *rem)
{
    unsigned long parts[4], r = 0, q[4];
    int i;
    U64 out;
    parts[0] = (a.hi >> 16) & 0xFFFFUL;
    parts[1] = a.hi & 0xFFFFUL;
    parts[2] = (a.lo >> 16) & 0xFFFFUL;
    parts[3] = a.lo & 0xFFFFUL;
    for (i = 0; i < 4; i++) {
        unsigned long cur = (r << 16) | parts[i];  /* < d * 2^16 <= 2^32 */
        q[i] = cur / d;
        r = cur % d;
    }
    out.hi = (q[0] << 16) | q[1];
    out.lo = (q[2] << 16) | q[3];
    *rem = r;
    return out;
}

int u64_divmod(U64 a, U64 b, U64 *q, U64 *r)
{
    U64 quo = U64_ZERO, rem = U64_ZERO;
    int i;
    if (u64_is_zero(b))
        return 0;
    if (a.hi == 0 && b.hi == 0) {
        quo.lo = a.lo / b.lo;
        rem.lo = a.lo % b.lo;
    } else if (b.hi == 0 && b.lo <= 65536UL) {
        unsigned long rr;
        quo = div_small(a, b.lo, &rr);
        rem.lo = rr;
    } else {
        /* restoring binary long division */
        for (i = 63; i >= 0; i--) {
            rem = u64_shl(rem, 1);
            if (i >= 32)
                rem.lo |= (a.hi >> (i - 32)) & 1;
            else
                rem.lo |= (a.lo >> i) & 1;
            if (u64_cmp(rem, b) >= 0) {
                rem = u64_sub(rem, b);
                if (i >= 32)
                    quo.hi |= 1UL << (i - 32);
                else
                    quo.lo |= 1UL << i;
            }
        }
    }
    if (q)
        *q = quo;
    if (r)
        *r = rem;
    return 1;
}

int i64_divmod(U64 a, U64 b, U64 *q, U64 *r)
{
    U64 qq, rr;
    if (u64_is_zero(b))
        return 0;
    if (u64_eq(a, I64_MIN) && u64_eq(b, U64_MAX)) {
        if (q)
            *q = I64_MIN;
        if (r)
            *r = U64_ZERO;
        return -1;
    }
    u64_divmod(abs_u(a), abs_u(b), &qq, &rr);
    if (SIGN(a) ^ SIGN(b))
        qq = i64_neg(qq);
    if (SIGN(a))
        rr = i64_neg(rr);
    if (q)
        *q = qq;
    if (r)
        *r = rr;
    return 1;
}

U64 u64_and(U64 a, U64 b)
{
    return u64_make(a.hi & b.hi, a.lo & b.lo);
}

U64 u64_or(U64 a, U64 b)
{
    return u64_make(a.hi | b.hi, a.lo | b.lo);
}

U64 u64_xor(U64 a, U64 b)
{
    return u64_make(a.hi ^ b.hi, a.lo ^ b.lo);
}

U64 u64_not(U64 a)
{
    return u64_make(~a.hi, ~a.lo);
}

U64 u64_shl(U64 a, unsigned n)
{
    if (n == 0)
        return a;
    if (n >= 64)
        return U64_ZERO;
    if (n >= 32)
        return u64_make(a.lo << (n - 32), 0);
    return u64_make((a.hi << n) | (a.lo >> (32 - n)), a.lo << n);
}

U64 u64_shr(U64 a, unsigned n)
{
    if (n == 0)
        return a;
    if (n >= 64)
        return U64_ZERO;
    if (n >= 32)
        return u64_make(0, a.hi >> (n - 32));
    return u64_make(a.hi >> n, (a.lo >> n) | (a.hi << (32 - n)));
}

U64 i64_sar(U64 a, unsigned n)
{
    U64 r;
    if (!SIGN(a))
        return u64_shr(a, n);
    if (n >= 64)
        return U64_MAX;
    /* ~(~a >> n) == a >> n arithmetically */
    r = u64_shr(u64_not(a), n);
    return u64_not(r);
}

static U64 low_mask(unsigned bits)
{
    if (bits >= 64)
        return U64_MAX;
    return u64_sub(u64_shl(U64_ONE, bits), U64_ONE);
}

U64 u64_trunc(U64 a, unsigned bits)
{
    return u64_and(a, low_mask(bits));
}

U64 i64_trunc(U64 a, unsigned bits)
{
    U64 t = u64_trunc(a, bits);
    if (bits < 64 && !u64_is_zero(u64_and(t, u64_shl(U64_ONE, bits - 1))))
        t = u64_or(t, u64_not(low_mask(bits)));
    return t;
}

int u64_fits_bits(U64 a, unsigned bits)
{
    return u64_eq(u64_trunc(a, bits), a);
}

int i64_fits_bits(U64 a, unsigned bits)
{
    return u64_eq(i64_trunc(a, bits), a);
}

int u64_mul_add_small(U64 *a, unsigned mul, unsigned add)
{
    U64 r;
    int ovf = u64_mul_ovf(*a, u64_from_ul(mul), &r);
    ovf |= u64_add_ovf(r, u64_from_ul(add), a);
    return ovf;
}

static int digit_value(int c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    if (c >= 'A' && c <= 'F')
        return c - 'A' + 10;
    return 99;
}

int u64_parse(const char *s, unsigned long len, unsigned base, U64 *out)
{
    U64 v = U64_ZERO;
    unsigned long i;
    int ovf = 0, ndig = 0, d;
    for (i = 0; i < len; i++) {
        if (s[i] == '_')
            continue;
        d = digit_value((unsigned char)s[i]);
        if (d >= (int)base)
            return 2;
        ovf |= u64_mul_add_small(&v, base, (unsigned)d);
        ndig++;
    }
    if (!ndig)
        return 2;
    *out = v;
    return ovf ? 1 : 0;
}

int u64_to_dec(U64 a, char *buf)
{
    char tmp[24];
    int n = 0, i;
    unsigned long rem;
    do {
        a = div_small(a, 10, &rem);
        tmp[n++] = (char)('0' + rem);
    } while (!u64_is_zero(a));
    for (i = 0; i < n; i++)
        buf[i] = tmp[n - 1 - i];
    buf[n] = 0;
    return n;
}

int i64_to_dec(U64 a, char *buf)
{
    if (SIGN(a)) {
        buf[0] = '-';
        return 1 + u64_to_dec(i64_neg(a), buf + 1);
    }
    return u64_to_dec(a, buf);
}

int u64_to_hex(U64 a, char *buf)
{
    static const char hex[] = "0123456789abcdef";
    char tmp[17];
    int n = 0, i;
    do {
        tmp[n++] = hex[a.lo & 15];
        a = u64_shr(a, 4);
    } while (!u64_is_zero(a));
    for (i = 0; i < n; i++)
        buf[i] = tmp[n - 1 - i];
    buf[n] = 0;
    return n;
}
