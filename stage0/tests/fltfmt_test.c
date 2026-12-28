/* fltfmt_test.c - tests for src/fltfmt.c (spec §17.3 trap.format.float).
 *
 *   build/fltfmt_test               fast mode (a few seconds)
 *   build/fltfmt_test exhaustive    20M random f64 patterns, 5M short
 *                                   decimals and every positive finite f32
 *                                   bit pattern (negatives give the same
 *                                   digits): about 3 hours on one core
 *   build/fltfmt_test f32 LO HI [STEP]
 *                                   f32 bit patterns LO, LO+STEP, .. < HI
 *                                   (hex bounds), for parallel shards
 *   build/fltfmt_test f64 N SEED    N random f64 patterns and N/4 short
 *                                   decimals from seed SEED, for shards
 *   build/fltfmt_test bench         ns/call timings only
 *
 * The reference is independent of fltfmt.c: for each n = 1, 2, ... it takes
 * glibc's sprintf("%.*e", n-1, v) - exact, and rounding ties to even in the
 * default rounding mode - as the correctly rounded n-digit candidate, and
 * checks whether it reads back; the first that does must equal flt_format's
 * digits and exponent exactly.  That checks both that the output reads back
 * and that no shorter candidate does.
 *
 * Read-back for f64 is glibc strtod (correctly rounded) compared bitwise.
 * For f32, strtod-then-(float) would round twice, so instead the decimal D
 * is compared with the f32 midpoints lo and hi around v, which are exact
 * doubles (25 significant bits).  Because rounding to double is monotone
 * and lo/hi are doubles, x = strtod(D) < M implies D < M and x > M implies
 * D > M; only when x == M is the comparison decided exactly, by comparing
 * D's digits with M's exact decimal expansion (sprintf "%.800e").  D reads
 * back iff lo < D < hi, with equality allowed when v's significand is even.
 *
 * Test values are built from bit patterns with ldexp, so no assumptions
 * about the layout of float/double in memory are needed. */
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "../src/fltfmt.h"

static long n_checked, n_failed;

/* ---- random numbers (xorshift32, masked so long width does not matter) */

static unsigned long rng = 2463534242UL;

static unsigned long rnd32(void)
{
    rng ^= (rng << 13) & 0xFFFFFFFFUL;
    rng ^= rng >> 17;
    rng ^= (rng << 5) & 0xFFFFFFFFUL;
    return rng & 0xFFFFFFFFUL;
}

/* ---- values from bit patterns */

/* f32 from its 32-bit pattern; NaN/inf patterns are not passed here */
static double f32_from_bits(unsigned long b)
{
    unsigned long e = (b >> 23) & 0xFF, f = b & 0x7FFFFFUL;
    double v = e == 0 ? ldexp((double)f, -149)
                      : ldexp((double)(f + 0x800000UL), (int)e - 150);
    return (b >> 31) & 1 ? -v : v;
}

/* f64 from sign, 11-bit exponent field and 52-bit fraction (hi 20 bits,
 * lo 32 bits); exponent field 0x7FF is not passed here */
static double f64_from_bits(int sign, unsigned long e, unsigned long fhi,
                            unsigned long flo)
{
    double f = (double)fhi * 4294967296.0 + (double)flo;
    double v = e == 0 ? ldexp(f, -1074)
                      : ldexp(f + 4503599627370496.0, (int)e - 1075);
    return sign ? -v : v;
}

/* ---- decimal strings */

/* A parsed decimal: sign, digits without leading/trailing zeros, and the
 * decimal exponent of the first digit.  Zero has nd == 0. */
typedef struct {
    int neg, nd, exp;
    char d[900];
} Dec;

static int parse_dec(const char *s, Dec *r)
{
    int point = -1, nraw = 0, lead = 0, seen = 0;
    r->neg = 0;
    r->nd = 0;
    if (*s == '-') {
        r->neg = 1;
        s++;
    }
    for (; *s; s++) {
        if (*s == '.') {
            if (point >= 0)
                return 0;
            point = nraw;
        } else if (*s >= '0' && *s <= '9') {
            if (!seen && *s == '0') {
                lead++;
            } else {
                seen = 1;
                if (r->nd >= (int)sizeof r->d)
                    return 0;
                r->d[r->nd++] = *s;
            }
            nraw++;
        } else {
            break;
        }
    }
    if (point < 0)
        point = nraw;
    r->exp = point - lead - 1;
    if (*s == 'e' || *s == 'E')
        r->exp += atoi(s + 1);
    while (r->nd > 0 && r->d[r->nd - 1] == '0')
        r->nd--;
    if (r->nd == 0)
        r->exp = 0;
    return 1;
}

/* compares magnitudes */
static int dec_cmp(const Dec *a, const Dec *b)
{
    int i, n;
    if (a->nd == 0 || b->nd == 0)
        return (a->nd != 0) - (b->nd != 0);
    if (a->exp != b->exp)
        return a->exp < b->exp ? -1 : 1;
    n = a->nd > b->nd ? a->nd : b->nd;
    for (i = 0; i < n; i++) {
        char x = i < a->nd ? a->d[i] : '0', y = i < b->nd ? b->d[i] : '0';
        if (x != y)
            return x < y ? -1 : 1;
    }
    return 0;
}

/* The spec's layout of a parsed nonzero-or-zero decimal (an independent
 * re-statement of §17.3, used to check the exact text). */
static void layout(const Dec *x, char *o)
{
    int i, e = x->exp, n = x->nd;
    char dig[900];
    memcpy(dig, x->d, (size_t)n);
    if (n == 0) {
        dig[0] = '0';
        n = 1;
        e = 0;
    }
    if (x->neg)
        *o++ = '-';
    if (e >= -5 && e < 17) {
        if (e < 0) {
            o += sprintf(o, "0.");
            for (i = 0; i < -e - 1; i++)
                *o++ = '0';
            memcpy(o, dig, (size_t)n);
            o += n;
        } else {
            for (i = 0; i <= e; i++)
                *o++ = i < n ? dig[i] : '0';
            *o++ = '.';
            if (n <= e + 1)
                *o++ = '0';
            for (i = e + 1; i < n; i++)
                *o++ = dig[i];
        }
        *o = 0;
    } else {
        *o++ = dig[0];
        *o++ = '.';
        if (n == 1)
            *o++ = '0';
        memcpy(o, dig + 1, (size_t)(n - 1));
        o += n - 1;
        sprintf(o, "e%c%02d", e < 0 ? '-' : '+', e < 0 ? -e : e);
    }
}

/* ---- read-back */

static int same_double(double a, double b)
{
    return a == b && (a != 0 || (1 / a > 0) == (1 / b > 0));
}

static int readback64(const char *s, double v)
{
    return same_double(strtod(s, 0), v);
}

/* sign of |D| - M for the decimal string s, given x = |strtod(s)| */
static int cmp_mid(const char *s, double x, double M)
{
    char buf[1000];
    Dec a, b;
    if (x != M)
        return x < M ? -1 : 1;
    sprintf(buf, "%.800e", M); /* exact: M has fewer than 800 digits */
    parse_dec(s, &a);
    parse_dec(buf, &b);
    return dec_cmp(&a, &b);
}

/* does s read back as the f32 value with pattern b (b's sign ignored)? */
static int readback32(const char *s, unsigned long b)
{
    double v, lo, hi, x = fabs(strtod(s, 0));
    int even = (b & 1) == 0, c;
    b &= 0x7FFFFFFFUL;
    v = f32_from_bits(b);
    lo = (v + (b == 0 ? -f32_from_bits(1) : f32_from_bits(b - 1))) / 2;
    hi = (v + (b == 0x7F7FFFFFUL ? ldexp(1.0, 128) : f32_from_bits(b + 1)))
         / 2;
    c = cmp_mid(s, x, lo);
    if (c < 0 || (c == 0 && !even))
        return 0;
    c = cmp_mid(s, x, hi);
    return c < 0 || (c == 0 && even);
}

/* ---- checking one value */

static void fail(const char *what, double v, int bits, const char *got,
                 const char *want)
{
    n_failed++;
    if (n_failed <= 20)
        printf("FAIL %s: f%d %.17g: got \"%s\", want \"%s\"\n", what,
               bits, v, got, want);
}

/* b32 is the f32 bit pattern when bits == 32 */
static void check(double v, int bits, unsigned long b32)
{
    char out[64], cand[64], want[1000];
    unsigned len;
    int n;
    Dec x, y;

    n_checked++;
    memset(out, 'X', sizeof out);
    len = flt_format(out, v, bits);
    if (len > 31 || strlen(out) != len) {
        fail("length", v, bits, out, "");
        return;
    }
    if (v == 0) {
        if (strcmp(out, same_double(v, 0.0) ? "0.0" : "-0.0") != 0)
            fail("zero", v, bits, out, "0.0");
        return;
    }
    for (n = 1; n <= 17; n++) {
        sprintf(cand, "%.*e", n - 1, v);
        if (bits == 64 ? readback64(cand, v) : readback32(cand, b32))
            break;
    }
    if (n > 17) {
        fail("reference found no candidate", v, bits, out, "");
        return;
    }
    parse_dec(cand, &y);
    layout(&y, want);
    if (strcmp(out, want) != 0) {
        fail("mismatch", v, bits, out, want);
        return;
    }
    /* redundant with the above, but cheap: the text itself reads back */
    parse_dec(out, &x);
    if (dec_cmp(&x, &y) != 0 || x.neg != (v < 0)
        || !(bits == 64 ? readback64(out, v) : readback32(out, b32)))
        fail("read-back", v, bits, out, want);
}

static void check64(double v)
{
    check(v, 64, 0);
}

static void check32b(unsigned long b)
{
    check(f32_from_bits(b), 32, b);
}

/* ---- known answers */

static void known(double v, int bits, const char *want)
{
    char out[64];
    n_checked++;
    flt_format(out, v, bits);
    if (strcmp(out, want) != 0) {
        n_failed++;
        printf("FAIL known: f%d %.17g: got \"%s\", want \"%s\"\n", bits, v,
               out, want);
    }
}

static void known_answers(void)
{
    double zero = 0.0, inf = HUGE_VAL;
    known(0.0, 64, "0.0");
    known(-zero, 64, "-0.0");
    known(-zero, 32, "-0.0");
    known(1.0, 64, "1.0");
    known(-1.0, 64, "-1.0");
    known(0.1, 64, "0.1");
    known(1.5, 64, "1.5");
    known(100.0, 64, "100.0");
    known(0.001, 64, "0.001");
    known(1e16, 64, "10000000000000000.0");
    known(12345678901234567.0, 64, "12345678901234568.0");
    known(1e17, 64, "1.0e+17");
    known(123456789012345680.0, 64, "1.2345678901234568e+17");
    known(0.00001, 64, "0.00001");
    known(0.000012345, 64, "0.000012345");
    known(0.000001, 64, "1.0e-06");
    known(2.5e-07, 64, "2.5e-07");
    known(1.0e+20, 64, "1.0e+20");
    known(1.0e-300, 64, "1.0e-300");
    known(5e-324, 64, "5.0e-324");
    known(ldexp(1.0, -1074), 64, "5.0e-324");
    known(-ldexp(1.0, -1074), 64, "-5.0e-324");
    known(ldexp(1.0, -1073), 64, "1.0e-323");
    known(DBL_MAX, 64, "1.7976931348623157e+308");
    known(DBL_MIN, 64, "2.2250738585072014e-308");
    known(ldexp(1.0, 63), 64, "9.223372036854776e+18");
    known(0.3, 64, "0.3");
    known(0.1 + 0.2, 64, "0.30000000000000004");
    known(1.0 / 3.0, 64, "0.3333333333333333");
    known(2.0 / 3.0, 64, "0.6666666666666666");
    known(9007199254740993.0, 64, "9007199254740992.0");
    known(inf, 64, "inf");
    known(-inf, 64, "-inf");
    known(inf, 32, "inf");
    known(-inf, 32, "-inf");
    known(inf - inf, 64, "nan");
    known(inf - inf, 32, "nan");
    known((float)0.1, 32, "0.1");
    known((float)0.1, 64, "0.10000000149011612");
    known((float)0.3, 32, "0.3");
    known((float)(1.0 / 3.0), 32, "0.33333334");
    known(16777216.0, 32, "16777216.0");
    known(16777217.0f, 32, "16777216.0");
    known(FLT_MAX, 32, "3.4028235e+38");
    known(FLT_MIN, 32, "1.1754944e-38");
    known(ldexp(1.0, -149), 32, "1.0e-45");
    known(ldexp(3.0, -149), 32, "4.0e-45");
    known((float)1e10, 32, "10000000000.0");
    known((float)1e17, 32, "1.0e+17");
    known(1e-5f, 32, "0.00001");
    known(1e-6f, 32, "1.0e-06");
    known((float)3.14159265358979, 32, "3.1415927");
    known(1.0, 32, "1.0");
    known(-2.5, 32, "-2.5");
}

/* ---- test sets */

static void f64_boundaries(void)
{
    int e, k;
    char s[32];
    double v;
    /* every power of two and its neighbours (exponent field and the
     * fraction extremes) */
    for (e = 0; e < 0x7FF; e++) {
        check64(f64_from_bits(0, (unsigned long)e, 0, 0));
        check64(f64_from_bits(0, (unsigned long)e, 0, 1));
        check64(f64_from_bits(1, (unsigned long)e, 0xFFFFFUL, 0xFFFFFFFFUL));
        check64(f64_from_bits(0, (unsigned long)e, 0xFFFFFUL, 0xFFFFFFFEUL));
        check64(f64_from_bits(0, (unsigned long)e, 0x80000UL, 0));
    }
    /* powers of ten and their neighbours */
    for (k = -324; k <= 308; k++) {
        sprintf(s, "1e%d", k);
        v = strtod(s, 0);
        if (v == 0)
            continue;
        check64(v);
        check64(v * (1 + DBL_EPSILON));
        if (v > DBL_MIN) {
            check64(v * (1 - DBL_EPSILON));
            check64(v * (1 - DBL_EPSILON / 2));
        }
    }
    /* the lowest and highest subnormals */
    for (k = 0; k < 20000; k++) {
        check64(f64_from_bits(0, 0, 0, (unsigned long)k));
        check64(f64_from_bits(0, 0, 0xFFFFFUL,
                              0xFFFFFFFFUL - (unsigned long)k));
    }
}

static void f64_random(long count)
{
    long i;
    for (i = 0; i < count; i++) {
        unsigned long hi = rnd32(), lo = rnd32();
        unsigned long e = (hi >> 20) & 0x7FF;
        if (e == 0x7FF)
            continue;
        check64(f64_from_bits((int)(hi >> 31), e, hi & 0xFFFFFUL, lo));
    }
}

/* decimals with few digits: exercises short outputs, exact ties in the
 * n-digit rounding and the positional/exponent boundary */
static void f64_short_decimals(long count)
{
    long i;
    char s[64];
    double v;
    for (i = 0; i < count; i++) {
        int nd = 1 + (int)(rnd32() % 17), j, e = (int)(rnd32() % 660) - 340;
        char *p = s;
        if (i & 1)
            e = (int)(rnd32() % 30) - 10;
        for (j = 0; j < nd; j++) {
            *p++ = (char)('0' + (j == 0 ? 1 + rnd32() % 9 : rnd32() % 10));
            if (j == 0)
                *p++ = '.';
        }
        sprintf(p, "%se%d", rnd32() % 4 == 0 ? "5" : "", e);
        v = strtod(s, 0);
        if (v <= DBL_MAX) /* skip overflow to inf */
            check64(v);
    }
}

static void f32_boundaries(void)
{
    unsigned long e, k;
    for (e = 0; e < 0xFF; e++) {
        check32b(e << 23);
        check32b((e << 23) | 1);
        check32b((e << 23) | 0x7FFFFFUL);
        check32b((e << 23) | 0x7FFFFEUL);
        check32b(0x80000000UL | (e << 23) | 0x400000UL);
    }
    for (k = 0; k < 20000; k++) {
        check32b(k);
        check32b(0x7FFFFFUL - k);
        check32b(0x7F7FFFFFUL - k);
        check32b(0x00800000UL + k);
    }
}

static void f32_random(long count)
{
    long i;
    for (i = 0; i < count; i++) {
        unsigned long b = rnd32();
        if (((b >> 23) & 0xFF) == 0xFF)
            continue;
        check32b(b);
    }
}

/* finite f32 patterns lo, lo+stride, ... below hi */
static void f32_range(unsigned long lo, unsigned long hi, unsigned long stride)
{
    unsigned long b, report = (lo | 0xFFFFFFUL) + 1;
    for (b = lo; b < hi; b += stride) {
        if (((b >> 23) & 0xFF) != 0xFF)
            check32b(b);
        if (b >= report) {
            printf("  f32 %08lx: %ld checked, %ld failed\n", b, n_checked,
                   n_failed);
            fflush(stdout);
            report = (b | 0xFFFFFFUL) + 1;
        }
    }
}

/* ---- timing */

static double seconds(clock_t c)
{
    return (double)c / CLOCKS_PER_SEC;
}

static void bench1(const char *name, const double *vals, int nv, int bits)
{
    char out[64];
    long reps = 200000, i;
    clock_t t0 = clock();
    for (i = 0; i < reps; i++)
        flt_format(out, vals[i % nv], bits);
    printf("  %-28s %7.0f ns/call\n", name,
           seconds(clock() - t0) / reps * 1e9);
}

static void bench(void)
{
    static double typ[] = { 1.5, 0.1, 3.14159, 100.0, 123456.789, 2.5e-07,
                            1e20, 0.30000000000000004 };
    static double rnd[1000], tiny[] = { 5e-324, 2.2250738585072014e-308,
                                        1.23456789e-310 },
                         huge[] = { 1.7976931348623157e+308, 1e300 },
                         f32[] = { 0.1f, 3.1415927f, 16777216.0f, 1e-45f };
    int i;
    for (i = 0; i < 1000; i++) {
        unsigned long hi = rnd32(), lo = rnd32();
        rnd[i] = f64_from_bits(0, 0x3FF + (hi >> 20) % 64 - 32,
                               hi & 0xFFFFFUL, lo);
    }
    printf("timing:\n");
    bench1("typical f64", typ, 8, 64);
    bench1("random f64 (17 digits)", rnd, 1000, 64);
    bench1("subnormal/min f64", tiny, 3, 64);
    bench1("huge f64", huge, 2, 64);
    bench1("f32", f32, 4, 32);
}

/* ---- main */

static void phase(const char *name, void (*f)(void))
{
    long c0 = n_checked, f0 = n_failed;
    clock_t t0 = clock();
    f();
    printf("  %-34s %10ld values %6.2f s %s\n", name, n_checked - c0,
           seconds(clock() - t0), n_failed > f0 ? "FAILED" : "ok");
    fflush(stdout);
}

static long rcount64, rcount32, rshort;
static void p_known(void) { known_answers(); }
static void p_b64(void) { f64_boundaries(); }
static void p_r64(void) { f64_random(rcount64); }
static void p_s64(void) { f64_short_decimals(rshort); }
static void p_b32(void) { f32_boundaries(); }
static void p_r32(void) { f32_random(rcount32); }
static void p_all32(void) { f32_range(0, 0x7F800000UL, 1); }

int main(int argc, char **argv)
{
    const char *mode = argc > 1 ? argv[1] : "fast";
    rcount64 = 100000;
    rcount32 = 200000;
    rshort = 50000;
    if (strcmp(mode, "bench") == 0) {
        bench();
        return 0;
    }
    if (strcmp(mode, "f32") == 0 && (argc == 4 || argc == 5)) {
        unsigned long lo = strtoul(argv[2], 0, 16);
        unsigned long hi = strtoul(argv[3], 0, 16);
        unsigned long stride = argc == 5 ? strtoul(argv[4], 0, 10) : 1;
        clock_t t0 = clock();
        f32_range(lo, hi, stride ? stride : 1);
        printf("f32 %08lx..%08lx step %lu: %ld checked, %ld failed, %.1f s\n",
               lo, hi, stride, n_checked, n_failed, seconds(clock() - t0));
        return n_failed != 0;
    }
    if (strcmp(mode, "f64") == 0 && argc == 4) {
        clock_t t0 = clock();
        rng = strtoul(argv[3], 0, 10) & 0xFFFFFFFFUL;
        if (rng == 0)
            rng = 1;
        f64_random(atol(argv[2]));
        f64_short_decimals(atol(argv[2]) / 4);
        printf("f64 seed %s: %ld checked, %ld failed, %.1f s\n", argv[3],
               n_checked, n_failed, seconds(clock() - t0));
        return n_failed != 0;
    }
    if (strcmp(mode, "exhaustive") == 0) {
        rcount64 = 20000000;
        rshort = 5000000;
    } else if (strcmp(mode, "fast") != 0) {
        fprintf(stderr, "usage: %s [fast | exhaustive | bench | "
                "f32 LO HI [STEP] | f64 N SEED]\n", argv[0]);
        return 2;
    }
    printf("fltfmt_test (%s):\n", mode);
    phase("known answers", p_known);
    phase("f64 boundaries", p_b64);
    phase("f64 random bit patterns", p_r64);
    phase("f64 short decimals", p_s64);
    phase("f32 boundaries", p_b32);
    if (strcmp(mode, "exhaustive") == 0)
        phase("f32 all positive finite patterns", p_all32);
    else
        phase("f32 random bit patterns", p_r32);
    printf("%ld checked, %ld failed\n", n_checked, n_failed);
    if (strcmp(mode, "fast") == 0)
        bench();
    return n_failed != 0;
}
