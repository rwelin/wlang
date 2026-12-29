/* fltparse_test.c - tests for src/fltparse.c (spec lex.float.round,
 * expr.untyped.float_value).
 *
 *   build/fltparse_test [N]    N random cases per check (default 10000)
 *
 * f64: flt_parse must agree bitwise with glibc's strtod (correctly
 * rounded) on decimals of random doubles printed with 1..25 significant
 * digits, on the exact decimal expansions of random f64 midpoints and on
 * those midpoints nudged up and down.  f32: the shortest f32 digits of a
 * random f32 (flt_format) must parse back to it, the exact decimal of the
 * midpoint between two neighbouring f32 values must round to the even one,
 * and the midpoint nudged by one unit in a far digit must round away from
 * or towards it -- the cases where rounding by way of f64 goes wrong.  Plus
 * fixed edge cases (overflow thresholds, subnormals, underscores, long
 * literals). */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../src/fltfmt.h"
#include "../src/fltparse.h"

static int fails;

static unsigned long rnd_state = 12345;
static unsigned long rnd(void)
{
    rnd_state = (rnd_state * 1103515245UL + 12345UL) & 0xFFFFFFFFUL;
    return rnd_state >> 1;
}

static int same(double a, double b)
{
    return memcmp(&a, &b, sizeof a) == 0;
}

static void check(const char *s, int bits, int want_ok, double want)
{
    double got = -1;
    int ok = flt_parse(s, (unsigned long)strlen(s), bits, &got);
    if (ok != want_ok || (ok && !same(got, want))) {
        if (fails < 20)
            printf("FAIL flt_parse(\"%.80s\", %d) = %d %.17g, want %d %.17g\n", s, bits, ok, got, want_ok, want);
        fails++;
    }
}

/* a random positive finite double from random bits */
static double rnd_f64(void)
{
    double m = ldexp((double)(rnd() & 0x1FFFFF), 32) + (double)(rnd() & 0xFFFF) * 65536.0 + (double)(rnd() & 0xFFFF);
    int e = (int)(rnd() % 2098) - 1074 - 52;
    return ldexp(m, e);
}

static double rnd_f32(void)
{
    double m = (double)(rnd() & 0xFFFFFF);
    int e = (int)(rnd() % 278) - 149;
    double v = ldexp(m, e);
    return (double)(float)v == v ? v : ldexp((double)(rnd() & 0x7FFFFF) + 8388608.0, -23);
}

/* the exact decimal expansion of v (a double), no exponent rounding */
static void exact(char *buf, double v)
{
    sprintf(buf, "%.800e", v);
}

/* appends digit d at the end of the mantissa (before 'e'): nudges up when
 * the mantissa already has all its exact digits */
static void nudge_up(char *buf)
{
    char *e = strchr(buf, 'e'), tail[16];
    strcpy(tail, e);
    strcpy(e, "0001");
    strcat(buf, tail);
}

/* decrements the mantissa by one unit in an appended far digit:
 * mantissa - 10^-k, for a mantissa that ends in nonzero digits */
static void nudge_down(char *buf)
{
    char *e = strchr(buf, 'e'), tail[16], *p;
    strcpy(tail, e);
    /* strip trailing zeros of the mantissa */
    for (p = e - 1; *p == '0'; p--)
        ;
    p[1] = 0;
    /* M - 10^-k = (M with last digit decremented) followed by 999... */
    if (*p == '.')
        return; /* cannot happen for a midpoint */
    (*p)--;
    strcat(buf, "9999");
    strcat(buf, tail);
}

int main(int argc, char **argv)
{
    long n = argc > 1 ? atol(argv[1]) : 10000L, i;
    static char buf[1000];
    char out[FLT_FMT_MAX];

    /* edge cases */
    check("0.0", 64, 1, 0.0);
    check("0_0.0_0e1_0", 64, 1, 0.0);
    check("1_000.5", 64, 1, 1000.5);
    check("1.7976931348623157e308", 64, 1, 1.7976931348623157e308);
    check("1.7976931348623158e308", 64, 1, 1.7976931348623157e308);
    check("1.7976931348623158079e308", 64, 1, 1.7976931348623157e308);
    check("1.797693134862315807937289714053e308", 64, 1, 1.7976931348623157e308);
    check("1.7976931348623158079372897140531e308", 64, 0, 0);
    check("1.7976931348623159e308", 64, 0, 0);
    check("1e309", 64, 0, 0);
    check("1e99999999999", 64, 0, 0);
    check("4.9406564584124654e-324", 64, 1, ldexp(1.0, -1074));
    check("2.4703282292062328e-324", 64, 1, ldexp(1.0, -1074));
    check("2.4703282292062327e-324", 64, 1, 0.0);
    check("1e-400", 64, 1, 0.0);
    check("1e-99999999999", 64, 1, 0.0);
    check("3.4028234663852886e38", 32, 1, ldexp(16777215.0, 104));
    check("3.4028235677973366e38", 32, 1, ldexp(16777215.0, 104));
    check("3.4028235677973367e38", 32, 0, 0);
    check("1e39", 32, 0, 0);
    check("1.000000059604644775390625", 32, 1, 1.0);
    check("1.0000000596046447753906250000001", 32, 1, 1.0 + ldexp(1.0, -23));
    check("1.0000000596046447753906249999999", 32, 1, 1.0);
    check("1.4012984643248171e-45", 32, 1, ldexp(1.0, -149));
    check("7.006492321624085e-46", 32, 1, 0.0);
    check("7.0064923216240862e-46", 32, 1, ldexp(1.0, -149));
    /* a long literal: 1 followed by 900 zeros, then a 1: above 10^900 */
    {
        char *p = buf;
        *p++ = '0';
        *p++ = '.';
        for (i = 0; i < 900; i++)
            *p++ = '0';
        strcpy(p, "1e902");
        check(buf, 64, 1, 10.0);
        /* 1 + 2^-53 (the midpoint above 1) followed by 850 zeros and a 1:
         * beyond 800 significant digits, the sticky digit rounds it up */
        strcpy(buf, "1.00000000000000011102230246251565404236316680908203125");
        p = buf + strlen(buf);
        for (i = 0; i < 850; i++)
            *p++ = '0';
        strcpy(p, "1");
        check(buf, 64, 1, 1.0 + ldexp(1.0, -52));
        p[0] = '0';
        check(buf, 64, 1, 1.0);
    }

    for (i = 0; i < n; i++) {
        double v = rnd_f64(), w;
        int digits = (int)(rnd() % 25) + 1;
        sprintf(buf, "%.*e", digits - 1, v);
        w = strtod(buf, 0);
        check(buf, 64, !(w > 1.7976931348623157e308), w);
        if (i % 8 == 0 && v < 1e300 && v > 1e-300) {
            /* the f64 midpoint above v, exact in long double (if it has
             * at least 54 bits, as on x86-64 and aarch64) */
            int e;
            long double m;
            frexp(v, &e);
            m = (long double)v + (long double)ldexp(1.0, e - 54);
            if (m - (long double)v != 0) {
                sprintf(buf, "%.800Le", m);
                check(buf, 64, 1, strtod(buf, 0));
                nudge_up(buf);
                check(buf, 64, 1, strtod(buf, 0));
                sprintf(buf, "%.800Le", m);
                nudge_down(buf);
                check(buf, 64, 1, strtod(buf, 0));
            }
        }
    }
    for (i = 0; i < n; i++) {
        double v = rnd_f32(), next, mid, even;
        int e;
        flt_format(out, v, 32);
        check(out, 32, 1, v);
        /* the neighbour above (for normal v: one unit in the 24th bit) */
        frexp(v, &e);
        next = v + ldexp(1.0, (e - 24 < -149 ? -149 : e - 24));
        if (next >= 3.4028234663852886e38 || next == v)
            continue;
        mid = (v + next) / 2; /* exact in double: 25 bits */
        even = fmod(v / ldexp(1.0, (e - 24 < -149 ? -149 : e - 24)), 2.0) == 0.0 ? v : next;
        exact(buf, mid);
        check(buf, 32, 1, even);
        nudge_up(buf);
        check(buf, 32, 1, next);
        exact(buf, mid);
        nudge_down(buf);
        check(buf, 32, 1, v);
    }
    if (fails) {
        printf("fltparse_test: %d failures\n", fails);
        return 1;
    }
    printf("fltparse tests passed (%ld random cases per check)\n", n);
    return 0;
}
