/* fltparse.c - see fltparse.h.
 *
 * Algorithm.  The literal is M * 10^E exactly, M an integer of at most 801
 * significant digits: digits beyond the 800th are replaced by one sticky
 * digit 1 if any of them is nonzero (no midpoint between two f64 values
 * needs more than 768 significant digits, so this never changes the
 * rounding).  Values below 10^-324 round to 0 and values of at least 10^309
 * to infinity for both float types, which bounds E.
 *
 * The value is the fraction N / D (N = M * 10^E, D = 1 for E >= 0; N = M,
 * D = 10^-E otherwise).  For the binary exponent e of the result's last
 * bit, q = floor(N / (D * 2^e)) is computed by binary long division; e is
 * chosen so that q has exactly p bits (p = 53 or 24), or e = emin for
 * subnormals.  The remainder decides the rounding (twice the remainder
 * against the divisor: above, or equal with q odd, rounds up).  All
 * arithmetic is exact, on 16-bit limbs held in unsigned long (which has at
 * least 32 bits), so the code is portable C89 and needs nothing from the
 * host's strtod. */
#include <math.h>
#include <string.h>
#include "fltparse.h"

#define PL 300 /* limbs of 16 bits: 4800 bits, above the 3900 needed */

typedef struct {
    int n;                 /* limbs in use; l[n-1] != 0 unless n == 0 */
    unsigned long l[PL];   /* little-endian 16-bit limbs */
} PBig;

/* b = b * mul + add, mul and add < 2^16 */
static void pb_muladd(PBig *b, unsigned long mul, unsigned long add)
{
    unsigned long carry = add;
    int i;
    for (i = 0; i < b->n; i++) {
        unsigned long t = b->l[i] * mul + carry;
        b->l[i] = t & 0xFFFFUL;
        carry = t >> 16;
    }
    while (carry) {
        b->l[b->n++] = carry & 0xFFFFUL;
        carry >>= 16;
    }
}

static void pb_set1(PBig *b)
{
    b->n = 1;
    b->l[0] = 1;
}

/* b *= 10^k, k >= 0 */
static void pb_mul_pow10(PBig *b, long k)
{
    static const unsigned long p10[4] = { 1, 10, 100, 1000 };
    for (; k >= 4; k -= 4)
        pb_muladd(b, 10000, 0);
    if (k)
        pb_muladd(b, p10[k], 0);
}

/* b *= 2^s, s >= 0 */
static void pb_shl(PBig *b, int s)
{
    int w = s / 16, r = s % 16, i;
    if (b->n == 0)
        return;
    if (r) {
        unsigned long carry = 0;
        for (i = 0; i < b->n; i++) {
            unsigned long t = (b->l[i] << r) | carry;
            b->l[i] = t & 0xFFFFUL;
            carry = t >> 16;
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

/* b /= 2 (b even or not: the low bit is dropped) */
static void pb_shr1(PBig *b)
{
    int i;
    for (i = 0; i < b->n; i++)
        b->l[i] = (b->l[i] >> 1) | (i + 1 < b->n ? (b->l[i + 1] & 1) << 15 : 0);
    while (b->n > 0 && b->l[b->n - 1] == 0)
        b->n--;
}

static int pb_cmp(const PBig *a, const PBig *b)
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
static void pb_sub(PBig *a, const PBig *b)
{
    unsigned long borrow = 0;
    int i;
    for (i = 0; i < a->n; i++) {
        unsigned long bi = (i < b->n ? b->l[i] : 0) + borrow;
        if (a->l[i] >= bi) {
            a->l[i] -= bi;
            borrow = 0;
        } else {
            a->l[i] = a->l[i] + 0x10000UL - bi;
            borrow = 1;
        }
    }
    while (a->n > 0 && a->l[a->n - 1] == 0)
        a->n--;
}

static int pb_bits(const PBig *b)
{
    int k = 0;
    unsigned long top;
    if (b->n == 0)
        return 0;
    for (top = b->l[b->n - 1]; top; top >>= 1)
        k++;
    return (b->n - 1) * 16 + k;
}

static PBig N, D, A, B, T;

int flt_parse(const char *s, unsigned long n, int bits, double *out)
{
    int p = bits == 32 ? 24 : 53, emin = bits == 32 ? -149 : -1074, emax = bits == 32 ? 128 : 1024;
    unsigned long i = 0;
    long E = 0, x = 0;
    int nd = 0, sticky = 0, dot = 0, neg = 0, e;
    /* digits not yet in N: up to 4 in chunk (chunkn of them), and before
     * them zeros pending zeros (not multiplied in unless a nonzero digit
     * follows, so trailing zeros cost nothing) */
    unsigned long chunk = 0;
    int chunkn = 0, zeros = 0;
    static const unsigned long p10[5] = { 1, 10, 100, 1000, 10000 };

    N.n = 0;
    for (; i < n; i++) {
        char c = s[i];
        if (c == '_')
            continue;
        if (c == '.') {
            dot = 1;
            continue;
        }
        if (c < '0' || c > '9')
            break;
        if (nd == 0 && c == '0') {
            if (dot)
                E--;
            continue;
        }
        if (nd < 800) {
            if (c == '0') {
                zeros++;
            } else {
                for (; zeros > 0; zeros--) {
                    chunk *= 10;
                    if (++chunkn == 4) {
                        pb_muladd(&N, 10000, chunk);
                        chunk = 0;
                        chunkn = 0;
                    }
                }
                chunk = chunk * 10 + (unsigned long)(c - '0');
                if (++chunkn == 4) {
                    pb_muladd(&N, 10000, chunk);
                    chunk = 0;
                    chunkn = 0;
                }
            }
            nd++;
            if (dot)
                E--;
        } else {
            if (c != '0')
                sticky = 1;
            if (!dot)
                E++;
        }
    }
    if (i < n && (s[i] == 'e' || s[i] == 'E')) {
        i++;
        if (i < n && (s[i] == '+' || s[i] == '-')) {
            neg = s[i] == '-';
            i++;
        }
        for (; i < n; i++)
            if (s[i] != '_' && x < 100000L)
                x = x * 10 + (s[i] - '0');
        E += neg ? -x : x;
    }
    if (nd == 0) {
        *out = 0.0;
        return 1;
    }
    if (chunkn)
        pb_muladd(&N, p10[chunkn], chunk);
    /* trailing zeros: N * 10^zeros * 10^E */
    if (sticky) {
        pb_mul_pow10(&N, zeros);
    } else {
        nd -= zeros;
        E += zeros;
    }
    if (sticky) {
        pb_muladd(&N, 10, 1);
        nd++;
        E--;
    }
    /* 10^(nd+E-1) <= value < 10^(nd+E) */
    if (nd + E > 309)
        return 0;
    if (nd + E < -324) {
        *out = 0.0;
        return 1;
    }
    pb_set1(&D);
    if (E >= 0)
        pb_mul_pow10(&N, E);
    else
        pb_mul_pow10(&D, -E);

    /* N/D is in [2^(bn-bd-1), 2^(bn-bd+1)), so q has p or p + 1 bits */
    e = pb_bits(&N) - pb_bits(&D) - p;
    for (;;) {
        int ee = e < emin ? emin : e, k, top = -1, c;
        double q = 0;
        memcpy(&A, &N, sizeof A);
        memcpy(&B, &D, sizeof B);
        if (ee >= 0)
            pb_shl(&B, ee);
        else
            pb_shl(&A, -ee);
        /* q = floor(A / B) < 2^(p+2), A = A mod B */
        memcpy(&T, &B, sizeof T);
        pb_shl(&T, p + 1);
        for (k = p + 1; k >= 0; k--, pb_shr1(&T)) {
            if (pb_cmp(&A, &T) >= 0) {
                pb_sub(&A, &T);
                if (top < 0)
                    top = k;
                q += ldexp(1.0, k);   /* exact: only bits below p count */
            }
        }
        if (ee == e && top >= p) {   /* p + 1 bits */
            e++;
            continue;
        }
        if (ee == e && top < p - 1) { /* not reached (see above); defensive */
            e--;
            continue;
        }
        /* round: compare 2 * remainder with the divisor */
        pb_shl(&A, 1);
        c = pb_cmp(&A, &B);
        if (c > 0 || (c == 0 && fmod(q, 2.0) != 0.0)) {
            q += 1.0;
            if (q == ldexp(1.0, p)) {
                q = ldexp(1.0, p - 1);
                ee++;
            }
        }
        /* q < 2^p, and q >= 2^(p-1) unless ee == emin: the value is at
         * least 2^emax iff ee + p - 1 >= emax */
        if (ee + p > emax)
            return 0;
        *out = ldexp(q, ee);
        return 1;
    }
}
