/* fltfmt.c - see fltfmt.h.
 *
 * Algorithm.  A finite nonzero value is v = m * 2^q exactly (m an integer of
 * at most p bits: p = 53 for f64, 24 for f32).  Its rounding interval is
 * bounded by the midpoints to its neighbours: v + 2^(q-1) above and
 * v - 2^(q-1) below, except at a power of two m = 2^(p-1) with q > qmin
 * (any power of two but the smallest normal), where the lower neighbour is
 * only half as far away and the lower midpoint is v - 2^(q-2).
 * A decimal reads back as v iff it lies strictly inside that interval, or
 * exactly on a midpoint when m is even (round-to-nearest, ties-to-even).
 *
 * The largest finite value has odd m (2^p - 1), so its upper midpoint is
 * exclusive by the even rule; this agrees with IEEE 754 §7.4, under which a
 * value of magnitude >= max + half an ulp rounds to infinity.  The smallest
 * subnormal (m = 1, odd) likewise excludes its lower midpoint, which rounds
 * to the even neighbour 0.  So no special cases are needed at either end.
 *
 * As in Steele & White / Dragon4, scale so that everything is an integer
 * over a common denominator S: v / 10^k = R / S with 1 <= R/S < 10, and the
 * distances from v to the upper and lower midpoints are Mp/S and Mm/S in
 * the same units (Mp is Mm or 2 Mm, so only Mm is kept).  Generating digits
 * one at a time (digit = floor(R/S), R = R mod S, then R, Mm *= 10) gives
 * after n digits the truncation D of v to n significant digits and its
 * remainder R/S in units of the last digit.  The spec's candidate is v correctly rounded to n digits (ties to
 * even on the last digit): D if 2R < S, D+1 if 2R > S.  D reads back iff
 * R < Mm (or R = Mm and m even); D+1 reads back iff S - R < Mp (or equal
 * and m even).  The first n whose candidate reads back is the answer; n <= 17
 * for f64 and n <= 9 for f32 always suffice.
 *
 * After cancelling common powers of two the bignums hold at most about
 * 800 bits (e.g. 2 * 2^53 * 5^308 for the smallest normal f64; 2^751 as S
 * for the smallest subnormal), growing by at most 17 decimal digits.  The
 * only multiplications are limb * f with f < 2^16, so a limb of LIMB_BITS
 * bits needs LIMB_BITS + 16 bits of unsigned long: 16-bit limbs always work
 * (unsigned long has at least 32 bits); 32-bit limbs are used when unsigned
 * long has at least 64, which halves the work.  -DFLTFMT_LIMB16 forces the
 * portable configuration, for testing it on 64-bit hosts. */
#include <limits.h>
#include <math.h>
#include <string.h>
#include "fltfmt.h"

#if !defined(FLTFMT_LIMB16) && (ULONG_MAX >> 31 >> 31) >= 3
#define LIMB_BITS 32
#define LIMB_MASK 0xFFFFFFFFUL
#define LIMB_BASE 4294967296.0
#else
#define LIMB_BITS 16
#define LIMB_MASK 0xFFFFUL
#define LIMB_BASE 65536.0
#endif
#define NLIMBS (1280 / LIMB_BITS)

typedef struct {
    int n;                    /* limbs in use; l[n-1] != 0 unless n == 0 */
    unsigned long l[NLIMBS];  /* little-endian LIMB_BITS-bit limbs */
} Big;

static void big_set(Big *b, unsigned long v)
{
    b->n = 0;
    while (v) {
        b->l[b->n++] = v & LIMB_MASK;
        v = v >> (LIMB_BITS / 2) >> (LIMB_BITS / 2); /* no UB if 32 = width */
    }
}

static void big_copy(Big *d, const Big *s)
{
    d->n = s->n;
    memcpy(d->l, s->l, (size_t)s->n * sizeof s->l[0]);
}

/* b *= f, f < 2^16 (so limb * f + carry fits in LIMB_BITS + 16 bits) */
static void big_mul_small(Big *b, unsigned long f)
{
    unsigned long carry = 0;
    int i;
    for (i = 0; i < b->n; i++) {
        unsigned long t = b->l[i] * f + carry;
        b->l[i] = t & LIMB_MASK;
        carry = t >> LIMB_BITS;
    }
    if (carry)
        b->l[b->n++] = carry;
}

/* b *= 2^s */
static void big_shl(Big *b, int s)
{
    int w = s / LIMB_BITS, r = s % LIMB_BITS, i;
    if (b->n == 0)
        return;
    if (r) {
        unsigned long carry = 0;
        for (i = 0; i < b->n; i++) {
            unsigned long t = (b->l[i] << r) | carry;
            b->l[i] = t & LIMB_MASK;
            carry = t >> LIMB_BITS;
        }
        if (carry)
            b->l[b->n++] = carry;
    }
    if (w) {
        for (i = b->n - 1; i >= 0; i--)
            b->l[i + w] = b->l[i];
        for (i = 0; i < w; i++)
            b->l[i] = 0;
        b->n += w;
    }
}

/* b *= 5^k, k >= 0 */
static void big_mul_pow5(Big *b, int k)
{
    static const unsigned long p5[6] = { 1, 5, 25, 125, 625, 3125 };
    for (; k >= 6; k -= 6)
        big_mul_small(b, 15625);
    if (k)
        big_mul_small(b, p5[k]);
}

static int big_cmp(const Big *a, const Big *b)
{
    int i;
    if (a->n != b->n)
        return a->n < b->n ? -1 : 1;
    for (i = a->n - 1; i >= 0; i--)
        if (a->l[i] != b->l[i])
            return a->l[i] < b->l[i] ? -1 : 1;
    return 0;
}

/* a -= b, requires a >= b */
static void big_sub(Big *a, const Big *b)
{
    unsigned long borrow = 0;
    int i;
    for (i = 0; i < a->n; i++) {
        unsigned long bi = (i < b->n ? b->l[i] : 0) + borrow;
        if (a->l[i] >= bi) {
            a->l[i] -= bi;
            borrow = 0;
        } else {
            a->l[i] = a->l[i] + (LIMB_MASK + 1) - bi;
            borrow = 1;
        }
    }
    while (a->n > 0 && a->l[a->n - 1] == 0)
        a->n--;
}

/* r = a + b (r may not alias) */
static void big_add(Big *r, const Big *a, const Big *b)
{
    unsigned long carry = 0;
    int i, n = a->n > b->n ? a->n : b->n;
    for (i = 0; i < n; i++) {
        unsigned long t = (i < a->n ? a->l[i] : 0) + (i < b->n ? b->l[i] : 0)
                          + carry;
        r->l[i] = t & LIMB_MASK;
        carry = t >> LIMB_BITS;
    }
    if (carry)
        r->l[n++] = carry;
    r->n = n;
}

/* Compares 2a with b without forming 2a. */
static int big_cmp_twice(const Big *a, const Big *b)
{
    int i, n = (a->n > b->n ? a->n : b->n) + 1;
    for (i = n - 1; i >= 0; i--) {
        unsigned long hi = i < a->n ? a->l[i] : 0;
        unsigned long lo = i > 0 && i - 1 < a->n ? a->l[i - 1] : 0;
        unsigned long x = ((hi << 1) | (lo >> (LIMB_BITS - 1))) & LIMB_MASK;
        unsigned long y = i < b->n ? b->l[i] : 0;
        if (x != y)
            return x < y ? -1 : 1;
    }
    return 0;
}

/* The limbs of b at positions top down to base, as a double (limbs above
 * b->n count as 0). */
static double big_top(const Big *b, int top, int base)
{
    double r = 0;
    int i;
    for (i = top; i >= base; i--)
        r = r * LIMB_BASE + (double)(i < b->n ? b->l[i] : 0);
    return r;
}

/* Requires 0 <= R < 10 S.  Sets R = R mod S and returns floor(R / S).  The
 * quotient is estimated as rt/st, where st is S's top three limbs and rt
 * R's limbs at the same positions and one above (if S is shorter, all of
 * it).  Truncating the lower limbs perturbs the ratio by a relative error
 * below 2^-31 (st >= 2^32 when there are lower limbs) and the double
 * arithmetic by 2^-52, so with R/S < 10 the floor is off by at most one
 * either way; the corrections below fix that. */
static int big_digit(Big *R, const Big *S)
{
    int top = S->n - 1, base = top >= 2 ? top - 2 : 0, d, i, n;
    unsigned long carry, borrow;
    double est;
    if (R->n < S->n)
        return 0;
    est = big_top(R, top + 1, base) / big_top(S, top, base);
    d = (int)est;
    if (d > 9)
        d = 9;
    if (d > 0) {
        /* R -= d * S */
        n = R->n;
        carry = 0;
        borrow = 0;
        for (i = 0; i < n; i++) {
            unsigned long t = carry, sub;
            if (i < S->n)
                t += S->l[i] * (unsigned long)d;
            sub = (t & LIMB_MASK) + borrow;
            carry = t >> LIMB_BITS;
            if (R->l[i] >= sub) {
                R->l[i] -= sub;
                borrow = 0;
            } else {
                R->l[i] = R->l[i] + (LIMB_MASK + 1) - sub;
                borrow = 1;
            }
        }
        if (carry + borrow) {
            /* went negative (the estimate was one too big): add S back;
             * the wrap-around cancels the outstanding borrow */
            carry = 0;
            for (i = 0; i < n; i++) {
                unsigned long t = R->l[i] + (i < S->n ? S->l[i] : 0) + carry;
                R->l[i] = t & LIMB_MASK;
                carry = t >> LIMB_BITS;
            }
            d--;
        }
        while (R->n > 0 && R->l[R->n - 1] == 0)
            R->n--;
    }
    if (big_cmp(R, S) >= 0) {
        big_sub(R, S);
        d++;
    }
    return d;
}

/* Splits finite positive v into m * 2^q with m < 2^p, normalised (m >=
 * 2^(p-1)) unless q == qmin.  frexp/ldexp are exact for IEEE doubles, and
 * the f32 case relies on v being exactly an f32 value. */
static void decompose(double v, int p, int qmin, double *m, int *q)
{
    int e;
    double f = frexp(v, &e); /* v = f * 2^e, 0.5 <= f < 1 */
    if (e - p >= qmin) {
        *m = ldexp(f, p);
        *q = e - p;
    } else {
        *m = ldexp(f, e - qmin); /* subnormal: an integer < 2^(p-1) */
        *q = qmin;
    }
}

/* Sets b to the integer-valued double m (0 <= m < 2^53). */
static void big_set_double(Big *b, double m)
{
    b->n = 0;
    while (m > 0) {
        double hi = floor(m / LIMB_BASE);
        b->l[b->n++] = (unsigned long)(m - hi * LIMB_BASE);
        m = hi;
    }
}

/* Shortest correctly-rounded digits of positive finite v: writes the
 * digits (ASCII, no trailing zeros) to dig and returns their count; *exp10
 * gets the decimal exponent of the first digit. */
static int shortest(double v, int bits, char *dig, int *exp10)
{
    int p = bits == 32 ? 24 : 53;
    int qmin = bits == 32 ? -149 : -1074;
    double md;
    int q, k, n, i, even, asym, e2, g, k5r, k5s, rexp, mexp, sexp, c;
    Big R, S, Mm, T;

    decompose(v, p, qmin, &md, &q);
    even = fmod(md, 2.0) == 0.0;
    asym = md == ldexp(1.0, p - 1) && q > qmin;

    /* Estimate k = floor(log10 v) from floor(log2 v) = e2 - 1; off by at
     * most one, fixed up below. */
    frexp(v, &e2);
    k = (int)floor((e2 - 1) * 0.30102999566398114);

    /* R/S = v / 10^k and Mm/S = the lower half-gap 2^(q-g) / 10^k, with
     * g = 2 in the asymmetric case and 1 otherwise; the upper half-gap is
     * Mp = Mm * 2^(g-1).  Multiplying through by 2^g makes them integers:
     *     R = m * 2^(q+g) * 10^-k,  Mm = 2^q * 10^-k,  S = 2^g * 10^k,
     * where the factors 10^+-k go to the numerators or the denominator by
     * the sign of k.  Common powers of two are cancelled to keep the
     * numbers short (about 750 instead of 1080 bits in the worst case). */
    g = asym ? 2 : 1;
    k5r = k < 0 ? -k : 0;
    k5s = k > 0 ? k : 0;
    rexp = q + g + k5r;
    mexp = q + k5r;
    sexp = g + k5s;
    c = mexp < sexp ? mexp : sexp;
    big_set_double(&R, md);
    big_mul_pow5(&R, k5r);
    big_shl(&R, rexp - c);
    big_set(&Mm, 1);
    big_mul_pow5(&Mm, k5r);
    big_shl(&Mm, mexp - c);
    big_set(&S, 1);
    big_mul_pow5(&S, k5s);
    big_shl(&S, sexp - c);

    for (;;) {
        /* want S <= R < 10 S */
        if (big_cmp(&R, &S) < 0) {
            k--;
            big_mul_small(&R, 10);
            big_mul_small(&Mm, 10);
            continue;
        }
        big_copy(&T, &S);
        big_mul_small(&T, 10);
        if (big_cmp(&R, &T) >= 0) {
            k++;
            big_copy(&S, &T);
            continue;
        }
        break;
    }

    for (n = 1;; n++) {
        int d, up, ok;
        d = big_digit(&R, &S);
        dig[n - 1] = (char)('0' + d);

        /* Round to n digits (2R against S, ties to even), then check the
         * candidate against the half-gap on its side. */
        c = big_cmp_twice(&R, &S);
        up = c > 0 || (c == 0 && (d & 1));
        if (up) {
            big_add(&T, &R, &Mm); /* reads back iff S - R < Mp */
            if (asym) {
                Big U;
                big_add(&U, &T, &Mm);
                big_copy(&T, &U);
            }
            c = big_cmp(&T, &S);
            ok = c > 0 || (c == 0 && even);
        } else {
            c = big_cmp(&R, &Mm); /* reads back iff R < Mm */
            ok = c < 0 || (c == 0 && even);
        }
        if (ok || n >= 17) { /* n >= 17: cannot happen; defensive */
            if (up) {
                for (i = n - 1; i >= 0 && dig[i] == '9'; i--)
                    dig[i] = '0';
                if (i >= 0) {
                    dig[i]++;
                } else { /* 99..9 + 1 = 10^n */
                    dig[0] = '1';
                    k++;
                }
            }
            while (n > 1 && dig[n - 1] == '0')
                n--;
            *exp10 = k;
            return n;
        }
        big_mul_small(&R, 10);
        big_mul_small(&Mm, 10);
    }
}

unsigned flt_format(char *out, double d, int bits)
{
    char dig[20], *o = out;
    int n, e, i;

    if (d != d) {
        strcpy(out, "nan");
        return 3;
    }
    if (d < 0) {
        *o++ = '-';
        d = -d;
    } else if (d == 0) {
        /* -0.0 compares equal to 0.0 but differs in its bytes */
        static const double pz = 0.0;
        if (memcmp(&d, &pz, sizeof d) != 0)
            *o++ = '-';
    }
    if (d > 1.0 && d * 0.5 == d) { /* infinity, without needing <float.h> */
        strcpy(o, "inf");
        return (unsigned)(o - out) + 3;
    }
    if (d == 0) {
        dig[0] = '0';
        n = 1;
        e = 0;
    } else {
        n = shortest(d, bits, dig, &e);
    }

    if (e >= -5 && e < 17) {
        if (e < 0) {
            *o++ = '0';
            *o++ = '.';
            for (i = -1; i > e; i--)
                *o++ = '0';
            for (i = 0; i < n; i++)
                *o++ = dig[i];
        } else {
            for (i = 0; i <= e; i++)
                *o++ = i < n ? dig[i] : '0';
            *o++ = '.';
            if (n > e + 1)
                for (i = e + 1; i < n; i++)
                    *o++ = dig[i];
            else
                *o++ = '0';
        }
    } else {
        *o++ = dig[0];
        *o++ = '.';
        if (n == 1)
            *o++ = '0';
        for (i = 1; i < n; i++)
            *o++ = dig[i];
        *o++ = 'e';
        *o++ = e < 0 ? '-' : '+';
        if (e < 0)
            e = -e;
        if (e >= 100)
            *o++ = (char)('0' + e / 100);
        *o++ = (char)('0' + e / 10 % 10);
        *o++ = (char)('0' + e % 10);
    }
    *o = 0;
    return (unsigned)(o - out);
}
