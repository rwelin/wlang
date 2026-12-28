/* u64_test.c - tests for src/u64.c.
 *
 * Known-answer vectors run everywhere.  Where unsigned long has at least 64
 * bits, random and edge-case operands are also checked against native
 * arithmetic. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include "../src/u64.h"

static int failures, checks;

#define CHECK(cond, what) do { checks++; if (!(cond)) { failures++; \
    if (failures < 50) printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, what); } } while (0)

static U64 dec(const char *s)
{
    U64 v = U64_ZERO;
    int rc = u64_parse(s, (unsigned long)strlen(s), 10, &v);
    CHECK(rc == 0, s);
    return v;
}

static int is_dec(U64 v, const char *s)
{
    char buf[32];
    u64_to_dec(v, buf);
    return strcmp(buf, s) == 0;
}

static int is_idec(U64 v, const char *s)
{
    char buf[32];
    i64_to_dec(v, buf);
    return strcmp(buf, s) == 0;
}

static void known_answers(void)
{
    U64 a, b, q, r;
    char buf[32];
    CHECK(is_dec(U64_MAX, "18446744073709551615"), "max to dec");
    CHECK(is_idec(I64_MIN, "-9223372036854775808"), "min to dec");
    CHECK(is_idec(I64_MAX, "9223372036854775807"), "imax to dec");
    CHECK(is_dec(U64_ZERO, "0"), "zero");
    CHECK(u64_eq(dec("18446744073709551615"), U64_MAX), "parse max");
    CHECK(u64_parse("18446744073709551616", 20, 10, &a) == 1, "parse overflow");
    CHECK(u64_parse("ffffffffffffffff", 16, 16, &a) == 0 && u64_eq(a, U64_MAX), "parse hex max");
    CHECK(u64_parse("1_0000_0000_0000_0000", 21, 16, &a) == 1, "parse hex overflow");
    CHECK(u64_parse("1777777777777777777777", 22, 8, &a) == 0 && u64_eq(a, U64_MAX), "parse oct max");
    CHECK(u64_parse("2000000000000000000000", 22, 8, &a) == 1, "parse oct overflow");
    CHECK(u64_parse("1010", 4, 2, &a) == 0 && u64_eq(a, u64_from_ul(10)), "parse bin");
    CHECK(u64_parse("102", 3, 2, &a) == 2, "parse bad digit");
    CHECK(u64_parse("", 0, 10, &a) == 2, "parse empty");
    CHECK(u64_parse("1_000_000", 9, 10, &a) == 0 && u64_eq(a, u64_from_ul(1000000UL)), "underscores");
    u64_to_hex(dec("3735928559"), buf);
    CHECK(strcmp(buf, "deadbeef") == 0, "hex");
    u64_to_hex(U64_MAX, buf);
    CHECK(strcmp(buf, "ffffffffffffffff") == 0, "hex max");

    a = dec("4294967296");  /* 2^32 */
    CHECK(is_dec(u64_mul(a, a), "0"), "2^64 wraps");
    CHECK(u64_mul_ovf(a, a, &r) == 1, "2^64 overflows");
    CHECK(is_dec(u64_mul(dec("4294967295"), dec("4294967295")), "18446744065119617025"), "mul32 max");
    CHECK(is_dec(u64_mul(dec("123456789012"), dec("98765")), "12193209766770180"), "mul");
    CHECK(u64_add_ovf(U64_MAX, U64_ONE, &r) == 1 && u64_is_zero(r), "add ovf");
    CHECK(u64_sub_ovf(U64_ZERO, U64_ONE, &r) == 1 && u64_eq(r, U64_MAX), "sub ovf");
    CHECK(i64_add_ovf(I64_MAX, U64_ONE, &r) == 1 && u64_eq(r, I64_MIN), "iadd ovf");
    CHECK(i64_sub_ovf(I64_MIN, U64_ONE, &r) == 1, "isub ovf");
    CHECK(i64_neg_ovf(I64_MIN, &r) == 1, "neg ovf");
    CHECK(i64_mul_ovf(I64_MIN, U64_MAX, &r) == 1, "imul MIN*-1");
    CHECK(i64_mul_ovf(I64_MIN, U64_ONE, &r) == 0 && u64_eq(r, I64_MIN), "imul MIN*1");
    CHECK(i64_mul_ovf(dec("4294967296"), i64_neg(dec("2147483648")), &r) == 0 && u64_eq(r, I64_MIN), "imul to MIN");
    CHECK(i64_mul_ovf(dec("4294967296"), dec("2147483648"), &r) == 1, "imul to 2^63");

    CHECK(u64_divmod(U64_MAX, dec("10"), &q, &r) == 1 && is_dec(q, "1844674407370955161") && is_dec(r, "5"), "div10");
    CHECK(u64_divmod(U64_MAX, dec("4294967296"), &q, &r) == 1 && is_dec(q, "4294967295") && is_dec(r, "4294967295"), "div 2^32");
    CHECK(u64_divmod(dec("12193209766770180"), dec("123456789012"), &q, &r) == 1 && is_dec(q, "98765") && is_dec(r, "0"), "div big");
    CHECK(u64_divmod(U64_ONE, U64_ZERO, &q, &r) == 0, "div0");
    b = i64_neg(dec("7"));
    CHECK(i64_divmod(b, dec("2"), &q, &r) == 1 && is_idec(q, "-3") && is_idec(r, "-1"), "idiv trunc");
    CHECK(i64_divmod(dec("7"), i64_neg(dec("2")), &q, &r) == 1 && is_idec(q, "-3") && is_idec(r, "1"), "idiv trunc2");
    CHECK(i64_divmod(I64_MIN, U64_MAX, &q, &r) == -1, "idiv ovf");
    CHECK(i64_cmp(I64_MIN, I64_MAX) < 0 && u64_cmp(I64_MIN, I64_MAX) > 0, "cmp");
    CHECK(i64_cmp(U64_MAX, U64_ZERO) < 0, "-1 < 0");

    CHECK(u64_eq(u64_shl(U64_ONE, 63), I64_MIN), "shl 63");
    CHECK(u64_is_zero(u64_shl(U64_ONE, 64)), "shl 64");
    CHECK(u64_eq(i64_sar(I64_MIN, 63), U64_MAX), "sar 63");
    CHECK(u64_eq(i64_sar(I64_MIN, 100), U64_MAX), "sar 100");
    CHECK(u64_eq(u64_shr(I64_MIN, 63), U64_ONE), "shr 63");
    CHECK(u64_eq(i64_trunc(dec("255"), 8), U64_MAX), "trunc i8");
    CHECK(u64_eq(u64_trunc(dec("511"), 8), dec("255")), "trunc u8");
    CHECK(i64_fits_bits(i64_neg(dec("128")), 8) && !i64_fits_bits(dec("128"), 8), "fits i8");
    CHECK(u64_fits_bits(dec("255"), 8) && !u64_fits_bits(dec("256"), 8), "fits u8");
    CHECK(u64_eq(i64_from_l(-1L), U64_MAX), "from_l -1");
    CHECK(u64_eq(i64_from_l(LONG_MIN), u64_not(u64_from_ul((unsigned long)LONG_MAX))), "from_l min");
}

#if ((ULONG_MAX >> 31) >> 31) >= 3
/* ---- native cross-checks (unsigned long has 64 bits) ---- */

static unsigned long rng_state = 88172645463325252UL;

static unsigned long rnd(void)
{
    unsigned long x = rng_state;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    rng_state = x;
    return x;
}

static unsigned long pick(void)
{
    static const unsigned long special[] = {
        0UL, 1UL, 2UL, 3UL, 10UL, 0xFFFFUL, 0x10000UL, 0xFFFFFFFFUL, 0x100000000UL,
        0x7FFFFFFFFFFFFFFFUL, 0x8000000000000000UL, 0xFFFFFFFFFFFFFFFFUL,
        0xFFFFFFFFFFFFFFFEUL, 0x8000000000000001UL, 0x00000001FFFFFFFFUL
    };
    unsigned long r = rnd();
    switch (r % 6) {
    case 0: return special[(r >> 8) % (sizeof special / sizeof special[0])];
    case 1: return rnd() & 0xFFFFUL;
    case 2: return rnd() & 0xFFFFFFFFUL;
    case 3: return -(rnd() & 0xFFFFUL);
    default: return rnd();
    }
}

static long sl(unsigned long u) { return (long)u; }

static void native_checks(void)
{
    int i;
    char b1[32], b2[32];
    for (i = 0; i < 200000; i++) {
        unsigned long x = pick(), y = pick(), w;
        long sx = sl(x), sy = sl(y);
        U64 a = u64_from_ul(x), b = u64_from_ul(y), r, q, m;
        unsigned sh = (unsigned)(rnd() % 70);
        int o, eo;

        CHECK(u64_to_ul(a) == x, "roundtrip");
        o = u64_add_ovf(a, b, &r);
        CHECK(u64_to_ul(r) == x + y && o == (x + y < x), "add");
        o = u64_sub_ovf(a, b, &r);
        CHECK(u64_to_ul(r) == x - y && o == (x < y), "sub");
        o = u64_mul_ovf(a, b, &r);
        w = x * y;
        CHECK(u64_to_ul(r) == w && o == (x != 0 && w / x != y), "mul");

        o = i64_add_ovf(a, b, &r);
        w = x + y;
        eo = (sx < 0) == (sy < 0) && (sl(w) < 0) != (sx < 0);
        CHECK(u64_to_ul(r) == w && o == eo, "iadd");
        o = i64_sub_ovf(a, b, &r);
        w = x - y;
        eo = (sx < 0) != (sy < 0) && (sl(w) < 0) != (sx < 0);
        CHECK(u64_to_ul(r) == w && o == eo, "isub");
        o = i64_mul_ovf(a, b, &r);
        w = x * y;
        if ((sx == -1 && sy == LONG_MIN) || (sy == -1 && sx == LONG_MIN))
            eo = 1;
        else
            eo = sx != 0 && sl(w) / sx != sy;
        CHECK(u64_to_ul(r) == w && o == eo, "imul");

        if (y != 0) {
            CHECK(u64_divmod(a, b, &q, &m) == 1 && u64_to_ul(q) == x / y && u64_to_ul(m) == x % y, "divmod");
            o = i64_divmod(a, b, &q, &m);
            if (sx == LONG_MIN && sy == -1)
                CHECK(o == -1, "idivmod ovf");
            else
                CHECK(o == 1 && sl(u64_to_ul(q)) == sx / sy && sl(u64_to_ul(m)) == sx % sy, "idivmod");
        }
        CHECK(u64_cmp(a, b) == (x < y ? -1 : x > y ? 1 : 0), "cmp");
        CHECK(i64_cmp(a, b) == (sx < sy ? -1 : sx > sy ? 1 : 0), "icmp");
        CHECK(u64_to_ul(u64_shl(a, sh)) == (sh >= 64 ? 0 : x << sh), "shl");
        CHECK(u64_to_ul(u64_shr(a, sh)) == (sh >= 64 ? 0 : x >> sh), "shr");
        CHECK(sl(u64_to_ul(i64_sar(a, sh))) == (sh >= 64 ? (sx < 0 ? -1 : 0) : sx >> sh), "sar");
        CHECK(u64_to_ul(u64_and(a, b)) == (x & y) && u64_to_ul(u64_or(a, b)) == (x | y) &&
              u64_to_ul(u64_xor(a, b)) == (x ^ y) && u64_to_ul(u64_not(a)) == ~x, "bitops");

        u64_to_dec(a, b1);
        sprintf(b2, "%lu", x);
        CHECK(strcmp(b1, b2) == 0, "to_dec");
        i64_to_dec(a, b1);
        sprintf(b2, "%ld", sx);
        CHECK(strcmp(b1, b2) == 0, "i64_to_dec");
        u64_to_hex(a, b1);
        sprintf(b2, "%lx", x);
        CHECK(strcmp(b1, b2) == 0, "to_hex");
        CHECK(u64_parse(b1, (unsigned long)strlen(b1), 16, &r) == 0 && u64_to_ul(r) == x, "parse hex");
        sprintf(b2, "%lo", x);
        CHECK(u64_parse(b2, (unsigned long)strlen(b2), 8, &r) == 0 && u64_to_ul(r) == x, "parse oct");
        sprintf(b2, "%lu", x);
        CHECK(u64_parse(b2, (unsigned long)strlen(b2), 10, &r) == 0 && u64_to_ul(r) == x, "parse dec");
        {
            unsigned bits = 1 + (unsigned)(rnd() % 64);
            unsigned long mask = bits == 64 ? ~0UL : (1UL << bits) - 1;
            unsigned long t = x & mask;
            long st = (bits < 64 && (t >> (bits - 1)) & 1) ? sl(t | ~mask) : sl(t);
            CHECK(u64_to_ul(u64_trunc(a, bits)) == t, "trunc");
            CHECK(sl(u64_to_ul(i64_trunc(a, bits))) == st, "itrunc");
            CHECK(u64_fits_bits(a, bits) == (t == x), "fits");
            CHECK(i64_fits_bits(a, bits) == (st == sx), "ifits");
        }
    }
}
#else
static void native_checks(void)
{
    printf("u64_test: unsigned long < 64 bits, skipping native cross-checks\n");
}
#endif

int main(void)
{
    known_answers();
    native_checks();
    if (failures) {
        printf("u64_test: %d of %d checks failed\n", failures, checks);
        return 1;
    }
    printf("u64_test: %d checks passed\n", checks);
    return 0;
}
