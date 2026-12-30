/* ---- W C target runtime, part 2 (compiler/rt/body.c) ------------------
 *
 * Traps and the panic path (spec §17.2), the heap and the frame region
 * (§14.3, §14.6, §14.8), the System (§18.2, §18.3), instrumentation
 * (§23), the test runner (§19) and main.  The generated program defines
 * before this part: w_sdu (static data: poison header, 64 zero bytes,
 * static header, string data), w_tx (texts), w_sites, w_errs, w_tname,
 * w_errn, w_errm and their counts, W_OK_OFF/W_NOERR_OFF/W_HOST_OFF (data
 * offsets of "ok", "no error", "host"), w_init_consts, and W_MAIN_FN /
 * W_MAIN_SITE or the test table (W_NTESTS, w_test_names, w_test_call).
 */
#define W_SD (w_sdu.b)
#define W_F_STATIC 1U
#define W_F_FRAME 2U
#define W_F_POISON 4U

w_u32 w_cs;
w_u32 w_us;
size_t w_stack_lim;
w_u32 w_fr_g, w_fr_h;

/* ---- 64-bit emulation ---- */
#ifdef W_EMULATE
w_e64 w_e_k(w_u32 lo, w_u32 hi) { w_e64 r; r.h.lo = lo; r.h.hi = hi; return r; }
w_e64 w_e_s(w_i32 x) { return w_e_k((w_u32)x, x < 0 ? 0xFFFFFFFFU : 0U); }
w_e64 w_e_add(w_e64 a, w_e64 b) {
    w_u32 lo = a.h.lo + b.h.lo;
    return w_e_k(lo, a.h.hi + b.h.hi + (lo < a.h.lo ? 1U : 0U));
}
w_e64 w_e_sub(w_e64 a, w_e64 b) {
    return w_e_k(a.h.lo - b.h.lo, a.h.hi - b.h.hi - (a.h.lo < b.h.lo ? 1U : 0U));
}
static void w_mul32(w_u32 a, w_u32 b, w_u32 *lo, w_u32 *hi) {
    w_u32 a0 = a & 0xFFFFU, a1 = a >> 16, b0 = b & 0xFFFFU, b1 = b >> 16;
    w_u32 p00 = a0 * b0, p01 = a0 * b1, p10 = a1 * b0, p11 = a1 * b1;
    w_u32 mid = (p00 >> 16) + (p01 & 0xFFFFU) + (p10 & 0xFFFFU);
    *lo = (p00 & 0xFFFFU) | (mid << 16);
    *hi = p11 + (p01 >> 16) + (p10 >> 16) + (mid >> 16);
}
w_e64 w_e_mul(w_e64 a, w_e64 b) {
    w_u32 lo, hi;
    w_mul32(a.h.lo, b.h.lo, &lo, &hi);
    return w_e_k(lo, hi + a.h.lo * b.h.hi + a.h.hi * b.h.lo);
}
w_e64 w_e_and(w_e64 a, w_e64 b) { return w_e_k(a.h.lo & b.h.lo, a.h.hi & b.h.hi); }
w_e64 w_e_or(w_e64 a, w_e64 b) { return w_e_k(a.h.lo | b.h.lo, a.h.hi | b.h.hi); }
w_e64 w_e_xor(w_e64 a, w_e64 b) { return w_e_k(a.h.lo ^ b.h.lo, a.h.hi ^ b.h.hi); }
w_e64 w_e_not(w_e64 a) { return w_e_k(~a.h.lo, ~a.h.hi); }
w_e64 w_e_shl(w_e64 a, int n) {
    if (n == 0) return a;
    if (n >= 32) return w_e_k(0, a.h.lo << (n - 32));
    return w_e_k(a.h.lo << n, (a.h.hi << n) | (a.h.lo >> (32 - n)));
}
w_e64 w_e_shr(w_e64 a, int n, int sgn) {
    w_u32 fill = (sgn && (a.h.hi & 0x80000000U)) ? 0xFFFFFFFFU : 0U;
    int k;
    if (n == 0) return a;
    if (n >= 32) {
        k = n - 32;
        return w_e_k(k ? (a.h.hi >> k) | (fill << (32 - k)) : a.h.hi, fill);
    }
    return w_e_k((a.h.lo >> n) | (a.h.hi << (32 - n)), (a.h.hi >> n) | (fill << (32 - n)));
}
int w_e_cmp(w_e64 a, w_e64 b, int sgn) {
    w_u32 ah = a.h.hi, bh = b.h.hi;
    if (sgn) { ah ^= 0x80000000U; bh ^= 0x80000000U; }
    if (ah != bh) return ah < bh ? -1 : 1;
    if (a.h.lo != b.h.lo) return a.h.lo < b.h.lo ? -1 : 1;
    return 0;
}
static w_e64 w_e_neg(w_e64 a) { return w_e_sub(w_e_k(0, 0), a); }
w_e64 w_e_divrem(w_e64 a, w_e64 b, int sgn, int rem) {
    int na = sgn && W_ISNEG(a), nb = sgn && W_ISNEG(b), i;
    w_e64 q = w_e_k(0, 0), r = w_e_k(0, 0);
    if (na) a = w_e_neg(a);
    if (nb) b = w_e_neg(b);
    for (i = 63; i >= 0; i--) {
        r = w_e_shl(r, 1);
        if (i >= 32 ? (a.h.hi >> (i - 32)) & 1U : (a.h.lo >> i) & 1U) r.h.lo |= 1U;
        if (w_e_cmp(r, b, 0) >= 0) {
            r = w_e_sub(r, b);
            if (i >= 32) q.h.hi |= 1U << (i - 32); else q.h.lo |= 1U << i;
        }
    }
    if (rem) return na ? w_e_neg(r) : r;
    return na != nb ? w_e_neg(q) : q;
}
/* 64 x 64 -> 128 bits, unsigned: w[0] least significant */
static void w_mul128(w_e64 a, w_e64 b, w_u32 *w) {
    w_u32 lo, hi, x[4][2];
    int i, j, k;
    w_u32 av[2], bv[2];
    unsigned long acc;
    av[0] = a.h.lo; av[1] = a.h.hi; bv[0] = b.h.lo; bv[1] = b.h.hi;
    for (i = 0; i < 4; i++) w[i] = 0;
    for (i = 0; i < 2; i++) for (j = 0; j < 2; j++) {
        w_mul32(av[i], bv[j], &lo, &hi);
        x[i * 2 + j][0] = lo; x[i * 2 + j][1] = hi;
    }
    for (i = 0; i < 2; i++) for (j = 0; j < 2; j++) {
        w_u32 part[2];
        part[0] = x[i * 2 + j][0]; part[1] = x[i * 2 + j][1];
        for (k = 0; k < 2; k++) {
            int at = i + j + k;
            acc = (unsigned long)part[k];
            while (acc != 0 && at < 4) {
                w_u32 old = w[at];
                w[at] = old + (w_u32)acc;
                acc = (w[at] < old) ? 1UL : 0UL;
                at++;
            }
        }
    }
}
int w_e_ck(w_e64 *d, int op, w_e64 a, w_e64 b, int sgn) {
    w_e64 r;
    if (op == 0) {
        r = w_e_add(a, b);
        *d = r;
        if (!sgn) return w_e_cmp(r, a, 0) < 0;
        return W_ISNEG(a) == W_ISNEG(b) && W_ISNEG(r) != W_ISNEG(a);
    }
    if (op == 1) {
        r = w_e_sub(a, b);
        *d = r;
        if (!sgn) return w_e_cmp(a, b, 0) < 0;
        return W_ISNEG(a) != W_ISNEG(b) && W_ISNEG(r) != W_ISNEG(a);
    }
    {
        w_u32 w[4];
        int na = sgn && W_ISNEG(a), nb = sgn && W_ISNEG(b);
        *d = w_e_mul(a, b);
        if (!sgn) {
            w_mul128(a, b, w);
            return (w[2] | w[3]) != 0;
        }
        w_mul128(na ? w_e_neg(a) : a, nb ? w_e_neg(b) : b, w);
        if ((w[2] | w[3]) != 0) return 1;
        if (na != nb) return w[1] > 0x80000000U || (w[1] == 0x80000000U && w[0] != 0);
        return w[1] >= 0x80000000U;
    }
}
double w_e_tof64(w_e64 a, int sgn) {
    int neg = sgn && W_ISNEG(a);
    double d;
    if (neg) a = w_e_neg(a);
    d = (double)a.h.hi * 4294967296.0 + (double)a.h.lo;
    return neg ? -d : d;
}
float w_e_tof32(w_e64 a, int sgn) {
    int neg = sgn && W_ISNEG(a);
    double d;
    if (neg) a = w_e_neg(a);
    if (a.h.hi >= 0x200000U) {
        /* >= 2^53: keep a sticky bit below float precision (one rounding) */
        w_u32 sticky = (a.h.lo & 0x7FFU) != 0;
        a = w_e_shr(a, 11, 0);
        a.h.lo |= sticky;
        d = ((double)a.h.hi * 4294967296.0 + (double)a.h.lo) * 2048.0;
    } else {
        d = (double)a.h.hi * 4294967296.0 + (double)a.h.lo;
    }
    return (float)(neg ? -d : d);
}
w_e64 w_e_f2i(double d, int sgn) {
    int neg = d < 0;
    double m = neg ? -d : d, hi;
    w_e64 r;
    m = floor(m);
    hi = floor(m / 4294967296.0);
    r = w_e_k((w_u32)(m - hi * 4294967296.0), (w_u32)hi);
    (void)sgn;
    return neg ? w_e_neg(r) : r;
}
long w_e_tol(w_e64 a) {
    unsigned long u = ((unsigned long)a.h.hi << 16 << 16) | (unsigned long)a.h.lo;
    return (long)u;
}
w_e64 w_e_ofl(unsigned long x) { return w_e_k((w_u32)(x & 0xFFFFFFFFUL), (w_u32)((x >> 16 >> 16) & 0xFFFFFFFFUL)); }
size_t w_e_idx(w_e64 a) { return (size_t)a.h.lo | (((size_t)a.h.hi << 16) << 16); }
ptrdiff_t w_e_pd(w_e64 a) {
    if (W_ISNEG(a)) return -(ptrdiff_t)w_e_idx(w_e_neg(a));
    return (ptrdiff_t)w_e_idx(a);
}
w_e64 w_e_sz(size_t z) { return w_e_k((w_u32)(z & 0xFFFFFFFFU), (w_u32)(((z >> 16) >> 16) & 0xFFFFFFFFU)); }
w_e64 w_e_pds(ptrdiff_t z) { return z < 0 ? w_e_neg(w_e_sz((size_t)-z)) : w_e_sz((size_t)z); }
w_e64 w_e_p2u(w_rawptr p) { return w_e_sz((size_t)p); }
w_rawptr w_e_u2p(w_e64 a) { return (w_rawptr)w_e_idx(a); }
#endif

#if defined(W_NATIVE) && !defined(W_BUILTIN_CK)
int w_ck64s(w_i64 *d, int op, w_i64 a, w_i64 b) {
    w_i64 mx = (w_i64)(~(w_u64)0 >> 1), mn = -mx - 1;
    if (op == 0) { *d = W_ADDW_S(a, b); return (b > 0 && a > mx - b) || (b < 0 && a < mn - b); }
    if (op == 1) { *d = W_SUBW_S(a, b); return (b < 0 && a > mx + b) || (b > 0 && a < mn + b); }
    *d = W_MULW_S(a, b);
    if (a == 0 || b == 0) return 0;
    if ((a == -1 && b == mn) || (b == -1 && a == mn)) return 1;
    return *d / b != a;
}
int w_ck64u(w_u64 *d, int op, w_u64 a, w_u64 b) {
    if (op == 0) { *d = a + b; return *d < a; }
    if (op == 1) { *d = a - b; return a < b; }
    *d = a * b;
    return a != 0 && *d / a != b;
}
#endif
#if !((defined(__GNUC__) && __GNUC__ >= 5) || defined(__clang__))
int w_ck_n(void *d, int t, int op, long a, long b) {
    w_i64 x = W_IS(a), y = W_IS(b), r;
    w_u64 ux = W_IU((unsigned long)a), uy = W_IU((unsigned long)b), ur;
    int ov = 0;
    if (t >= W_T_U8) {
        if (op == 0) ov = W_CK_ADD_U(ur, ux, uy);
        else if (op == 1) ov = W_CK_SUB_U(ur, ux, uy);
        else ov = W_CK_MUL_U(ur, ux, uy);
        if (t == W_T_U8) { *(w_u8 *)d = (w_u8)W_LO(ur); return ov || W_GT_U(ur, W_IU(255)); }
        if (t == W_T_U16) { *(w_u16 *)d = (w_u16)W_LO(ur); return ov || W_GT_U(ur, W_IU(65535)); }
        *(w_u32 *)d = W_LO(ur);
        return ov || W_HI(ur) != 0;
    }
    if (op == 0) ov = W_CK_ADD_S(r, x, y);
    else if (op == 1) ov = W_CK_SUB_S(r, x, y);
    else ov = W_CK_MUL_S(r, x, y);
    if (t == W_T_I8) { *(w_i8 *)d = (w_i8)(w_u8)W_LO(r); return ov || W_LT_S(r, W_IS(-128)) || W_GT_S(r, W_IS(127)); }
    if (t == W_T_I16) { *(w_i16 *)d = (w_i16)(w_u16)W_LO(r); return ov || W_LT_S(r, W_IS(-32768)) || W_GT_S(r, W_IS(32767)); }
    *(w_i32 *)d = (w_i32)W_LO(r);
    return ov || W_LT_S(r, W_IS(-2147483647 - 1)) || W_GT_S(r, W_IS(2147483647));
}
#endif

/* ---- byte buffers ---- */
typedef struct { unsigned char *p; size_t n, cap; } w_buf;
static void w_oom(void) {
    fflush(stdout);
    fputs("w: out of memory in the runtime\n", stderr);
    abort();
}
static void w_put(w_buf *b, const void *p, size_t n) {
    if (b->n + n > b->cap) {
        size_t c = b->cap ? b->cap * 2 : 256;
        unsigned char *q;
        while (c < b->n + n) c *= 2;
        q = (unsigned char *)realloc(b->p, c);
        if (!q) w_oom();
        b->p = q;
        b->cap = c;
    }
    if (n) memcpy(b->p + b->n, p, n);
    b->n += n;
}
static void w_puts(w_buf *b, const char *s) { w_put(b, s, strlen(s)); }
static void w_putc(w_buf *b, int c) { unsigned char ch = (unsigned char)c; w_put(b, &ch, 1); }
static void w_put_u(w_buf *b, w_u64 x) {
    char t[24];
    int i = 24;
    do {
        t[--i] = (char)('0' + (int)W_LO(W_REM_U(x, W_IU(10))));
        x = W_DIV_U(x, W_IU(10));
    } while (!W_ISZ(x));
    w_put(b, t + i, (size_t)(24 - i));
}
static void w_put_i(w_buf *b, w_i64 x) {
    if (W_ISNEG(x)) {
        w_putc(b, '-');
        w_put_u(b, W_SUBW_U(W_IU(0), W_S2U(x)));
        return;
    }
    w_put_u(b, W_S2U(x));
}
static void w_put_tx(w_buf *b, w_u32 off, w_u32 n) { w_put(b, w_tx + off, n); }

/* ---- floats (trap.format.float) ----
 * Exact and independent of the C library's conversions, so that f32 values
 * are not double-rounded and every host gives the same text.  A finite
 * nonzero value is M * 2^q (M < 2^p, p = 53 or 24).  It reads back from a
 * decimal c iff c lies strictly between the midpoints to its neighbours,
 * L = (4M - 2) * 2^(q-2) and U = (4M + 2) * 2^(q-2) (L = (4M - 1) * 2^(q-2)
 * when M = 2^(p-1) and q is not the minimum: the next value below is half
 * as far), or on one of them when M is even (ties to even).  X = 4M *
 * 2^(q-2), L and U are computed exactly as decimal integers over the same
 * power of ten (for q - 2 < 0 by multiplying with 5^(2-q)); the candidate
 * with n digits is X's digit string rounded to n digits (ties to even). */
#define W_FD 1200                   /* decimal digits of the largest operand (~800) */
#define W_FL (W_FD / 4)             /* base-10^4 limbs */
typedef struct { int n; unsigned long l[W_FL]; } w_fbig;
static void w_fb_mul(w_fbig *b, unsigned long f) {
    unsigned long c = 0;
    int i;
    for (i = 0; i < b->n; i++) { c += b->l[i] * f; b->l[i] = c % 10000; c /= 10000; }
    while (c) { b->l[b->n++] = c % 10000; c /= 10000; }
}
/* b = 2^s (s >= 0) or 5^-s (s < 0); factors up to 2^18 / 5^8 keep limb * f
 * + carry below 2^32 */
static void w_fb_pow(w_fbig *b, int s) {
    b->n = 1; b->l[0] = 1;
    for (; s >= 18; s -= 18) w_fb_mul(b, 1UL << 18);
    if (s > 0) w_fb_mul(b, 1UL << s);
    for (; s <= -8; s += 8) w_fb_mul(b, 390625UL);
    for (; s < 0; s++) w_fb_mul(b, 5);
}
/* r = b * m, m an integer < 2^55 held in a double */
static void w_fb_mulm(w_fbig *r, const w_fbig *b, double m) {
    unsigned long md[6], c;
    int nm = 0, i, j;
    while (m > 0) { double t = fmod(m, 10000.0); md[nm++] = (unsigned long)t; m = (m - t) / 10000.0; }
    for (i = 0; i < b->n + nm; i++) r->l[i] = 0;
    for (j = 0; j < nm; j++) {
        c = 0;
        for (i = 0; i < b->n; i++) {
            c += r->l[i + j] + b->l[i] * md[j];
            r->l[i + j] = c % 10000; c /= 10000;
        }
        for (i = b->n + j; c; i++) { c += r->l[i]; r->l[i] = c % 10000; c /= 10000; }
    }
    r->n = b->n + nm;
    while (r->n > 1 && r->l[r->n - 1] == 0) r->n--;
}
/* r = a + f * b (sub: a - f * b, which must not be negative), f 1 or 2 */
static void w_fb_addmul(w_fbig *r, const w_fbig *a, const w_fbig *b, unsigned long f, int sub) {
    long c = 0;
    int i;
    for (i = 0; i < a->n; i++) {
        long y = i < b->n ? (long)(b->l[i] * f) : 0;
        c += (long)a->l[i] + (sub ? -y : y);
        if (c < 0) { long br = (9999 - c) / 10000; r->l[i] = (unsigned long)(c + br * 10000); c = -br; }
        else { r->l[i] = (unsigned long)c % 10000; c /= 10000; }
    }
    r->n = a->n;
    if (c > 0) r->l[r->n++] = (unsigned long)c;
    while (r->n > 1 && r->l[r->n - 1] == 0) r->n--;
}
/* the digits of b (no leading zeros) into d; returns the count */
static int w_fb_digits(const w_fbig *b, char *d) {
    int i, j, k = 0;
    unsigned long v = b->l[b->n - 1];
    char t[4];
    for (j = 0; v; j++) { t[j] = (char)('0' + v % 10); v /= 10; }
    while (j > 0) d[k++] = t[--j];
    for (i = b->n - 2; i >= 0; i--) {
        v = b->l[i];
        for (j = 3; j >= 0; j--) { d[k + j] = (char)('0' + v % 10); v /= 10; }
        k += 4;
    }
    return k;
}
/* compares the integer c[0..nc) followed by z zeros with d[0..nd) */
static int w_fd_cmp(const char *c, int nc, int z, const char *d, int nd) {
    int i;
    if (nc + z != nd) return nc + z < nd ? -1 : 1;
    for (i = 0; i < nd; i++) {
        char x = i < nc ? c[i] : '0';
        if (x != d[i]) return x < d[i] ? -1 : 1;
    }
    return 0;
}
static int w_fmt_float(double x, int bits, char *out) {
    static const double negz = -0.0;
    static w_fbig bp, bx, bl, bu;
    static int bps, bpset;
    static char dx[W_FD], dl[W_FD], du[W_FD];
    char dig[24];
    int n = 0, nd = 0, e = 0, i, neg, p, q, qmin, ex, lx, nl, nu, k, even;
    double ax, m;
    if (x != x) { strcpy(out, "nan"); return 3; }
    neg = x < 0 || (x == 0 && memcmp(&x, &negz, sizeof x) == 0);
    ax = neg ? -x : x;
    if (ax > DBL_MAX) { strcpy(out, neg ? "-inf" : "inf"); return neg ? 4 : 3; }
    if (bits == 32 && ax > FLT_MAX) { strcpy(out, neg ? "-inf" : "inf"); return neg ? 4 : 3; }
    if (ax == 0.0) {
        dig[0] = '0'; nd = 1; e = 0;
    } else {
        p = bits == 32 ? 24 : 53;
        qmin = bits == 32 ? -149 : -1074;
        (void)frexp(ax, &ex);
        q = ex - p;
        if (q < qmin) q = qmin;
        m = ldexp(ax, -q);
        even = fmod(m, 2.0) == 0.0;
        if (!bpset || bps != q - 2) { w_fb_pow(&bp, q - 2); bps = q - 2; bpset = 1; }   /* the unit 2^(q-2) */
        w_fb_mulm(&bx, &bp, 4 * m);
        w_fb_addmul(&bu, &bx, &bp, 2, 0);
        w_fb_addmul(&bl, &bx, &bp, m == ldexp(1.0, p - 1) && q > qmin ? 1 : 2, 1);
        lx = w_fb_digits(&bx, dx);
        nl = w_fb_digits(&bl, dl);
        nu = w_fb_digits(&bu, du);
        k = q - 2 < 0 ? 2 - q : 0;      /* X = value * 10^k */
        for (nd = 1; nd < lx; nd++) {
            int up = 0, z = lx - nd, c1, c2;
            /* round dx to nd digits, ties to even */
            if (dx[nd] > '5') up = 1;
            else if (dx[nd] == '5') {
                for (i = nd + 1; i < lx && dx[i] == '0'; i++) {}
                up = i < lx || (dx[nd - 1] - '0') % 2 == 1;
            }
            memcpy(dig, dx, (size_t)nd);
            if (up) {
                for (i = nd - 1; i >= 0 && dig[i] == '9'; i--) dig[i] = '0';
                if (i >= 0) dig[i]++;
                else { dig[0] = '1'; z++; }   /* 99..9 -> 100..0: digits 1 then zeros */
            }
            c1 = w_fd_cmp(dig, nd, z, dl, nl);
            c2 = w_fd_cmp(dig, nd, z, du, nu);
            if ((c1 > 0 && c2 < 0) || (even && (c1 == 0 || c2 == 0))) {
                e = nd + z - 1 - k;
                break;
            }
        }
        if (nd == lx && lx < 24) { memcpy(dig, dx, (size_t)lx); e = lx - 1 - k; }
        while (nd > 1 && dig[nd - 1] == '0') nd--;
    }
    if (neg) out[n++] = '-';
    if (e >= -5 && e < 17) {
        if (e >= 0) {
            for (i = 0; i <= e; i++) out[n++] = i < nd ? dig[i] : '0';
            out[n++] = '.';
            if (nd > e + 1) { for (i = e + 1; i < nd; i++) out[n++] = dig[i]; }
            else out[n++] = '0';
        } else {
            out[n++] = '0';
            out[n++] = '.';
            for (i = 0; i < -e - 1; i++) out[n++] = '0';
            for (i = 0; i < nd; i++) out[n++] = dig[i];
        }
    } else {
        out[n++] = dig[0];
        out[n++] = '.';
        if (nd > 1) { for (i = 1; i < nd; i++) out[n++] = dig[i]; }
        else out[n++] = '0';
        out[n++] = 'e';
        out[n++] = e < 0 ? '-' : '+';
        if (e < 0) e = -e;
        if (e >= 100) out[n++] = (char)('0' + e / 100);
        out[n++] = (char)('0' + (e / 10) % 10);
        out[n++] = (char)('0' + e % 10);
    }
    out[n] = 0;
    return n;
}
/* min and max of floats (builtin.minmax.float): a NaN operand is the
 * result (the first if both are); otherwise the smaller (larger) value, with
 * -0.0 below +0.0. */
static int w_fneg(double a) {
    static const double negz = -0.0;
    return a < 0 || (a == 0 && memcmp(&a, &negz, sizeof a) == 0);
}
double w_fmin(double a, double b) {
    if (a != a) return a;
    if (b != b) return b;
    if (a < b) return a;
    if (b < a) return b;
    return w_fneg(a) ? a : b;
}
double w_fmax(double a, double b) {
    if (a != a) return a;
    if (b != b) return b;
    if (a > b) return a;
    if (b > a) return b;
    return w_fneg(a) ? b : a;
}
float w_f64_to_f32(double d) {
    double a = d < 0 ? -d : d;
    if (a != a) return (float)d;
    if (a >= 3.4028235677973366e38) return d < 0 ? -(float)HUGE_VAL : (float)HUGE_VAL;
    return (float)d;
}
double w_f64_of(w_u32 hi, w_u32 lo) {
    double d;
    unsigned char b[8];
    int i;
    for (i = 0; i < 4; i++) { b[i] = (unsigned char)(lo >> (8 * i)); b[4 + i] = (unsigned char)(hi >> (8 * i)); }
    memcpy(&d, b, 8);
    return d;
}
float w_f32_of(w_u32 bits) {
    float f;
    unsigned char b[4];
    int i;
    for (i = 0; i < 4; i++) b[i] = (unsigned char)(bits >> (8 * i));
    memcpy(&f, b, 4);
    return f;
}

/* ---- static strings ---- */
static w_slice w_sref(w_u32 off, w_u32 n) {
    w_slice s;
    memset(&s, 0, sizeof s);
    if (n == 0) return s;
    s.addr = (w_rawptr)W_SD + 96 + off;
    s.gen = 0;
    s.hoff = 16 + off;
    s.len = W_IU(n);
    return s;
}
w_slice w_type_name(w_u32 tid) {
    if (tid == W_HOST_TID) return w_sref(W_HOST_OFF, 4);
    if (tid < W_NTNAMES) return w_sref(w_tname[tid][0], w_tname[tid][1]);
    return w_sref(0, 0);
}
w_slice w_error_name(w_u32 e, int message) {
    if (e == 0) return message ? w_sref(W_NOERR_OFF, 8) : w_sref(W_OK_OFF, 2);
    if (e < W_NERRS) return message ? w_sref(w_errm[e][0], w_errm[e][1]) : w_sref(w_errn[e][0], w_errn[e][1]);
    return w_sref(0, 0);
}
/* blob relocations (ir.md §3) */
void w_rel_str(void *p, w_u32 at, w_u32 off, w_u32 len) {
    w_slice s = w_sref(off, len);
    memcpy((unsigned char *)p + at, &s, 24);
}
void w_rel_fn(void *p, w_u32 at, w_fnptr f) { memcpy((unsigned char *)p + at, &f, sizeof f); }
void w_rel_poison(void *p, w_u32 at) {
    w_ref r;
    r.addr = (w_rawptr)W_SD + 16;
    r.gen = W_RETIRED;
    r.hoff = 16;
    memcpy((unsigned char *)p + at, &r, 16);
}
w_u32 w_hgen(const unsigned char *h) { w_u32 g; memcpy(&g, h, 4); return g; }
static w_u32 w_hflags(const unsigned char *h) { w_u32 f; memcpy(&f, h + 4, 4); return f; }
static void w_hset(unsigned char *h, w_u32 gen, w_u32 flags, size_t size) {
    w_u64 s = W_SZ(size);
    memcpy(h, &gen, 4);
    memcpy(h + 4, &flags, 4);
    memcpy(h + 8, &s, 8);
}

/* ---- instrumentation (spec §23) ---- */
#if W_INSTR
typedef struct { const unsigned char *name; w_u32 len; int zone, trap; double ts, dur; w_i64 value; } w_event;
typedef struct { const unsigned char *name; w_u32 len; double t0; } w_zone;
typedef struct { const unsigned char *name; w_u32 len; int zone; w_i64 n; } w_total;
static w_event *w_ev; static size_t w_nev, w_cev;
static w_zone *w_oz; static size_t w_noz, w_coz;
static w_total *w_tot; static size_t w_ntot, w_ctot;
static double w_t0; static int w_t0set;
static double w_now(void) {
    double t;
#ifndef W_NO_POSIX
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    t = (double)ts.tv_sec * 1e9 + (double)ts.tv_nsec;
#else
    t = (double)clock() * (1e9 / CLOCKS_PER_SEC);
#endif
    if (!w_t0set) { w_t0set = 1; w_t0 = t; }
    return t - w_t0;
}
static void *w_grow(void *p, size_t *cap, size_t need, size_t es) {
    if (need > *cap) {
        size_t c = *cap ? *cap * 2 : 64;
        while (c < need) c *= 2;
        p = realloc(p, c * es);
        if (!p) w_oom();
        *cap = c;
    }
    return p;
}
static w_total *w_total_of(const unsigned char *name, w_u32 len, int zone) {
    size_t i;
    for (i = 0; i < w_ntot; i++) {
        if (w_tot[i].zone == zone && w_tot[i].len == len && memcmp(w_tot[i].name, name, len) == 0) return &w_tot[i];
    }
    w_tot = (w_total *)w_grow(w_tot, &w_ctot, w_ntot + 1, sizeof(w_total));
    w_tot[w_ntot].name = name; w_tot[w_ntot].len = len; w_tot[w_ntot].zone = zone; w_tot[w_ntot].n = W_IS(0);
    return &w_tot[w_ntot++];
}
void w_zb(w_u32 off, w_u32 len) {
    w_oz = (w_zone *)w_grow(w_oz, &w_coz, w_noz + 1, sizeof(w_zone));
    w_oz[w_noz].name = W_SD + 96 + off; w_oz[w_noz].len = len; w_oz[w_noz].t0 = w_now();
    w_noz++;
}
static void w_zend(int trap) {
    w_zone z;
    w_event *e;
    w_total *t;
    if (w_noz == 0) return;
    z = w_oz[--w_noz];
    w_ev = (w_event *)w_grow(w_ev, &w_cev, w_nev + 1, sizeof(w_event));
    e = &w_ev[w_nev++];
    e->name = z.name; e->len = z.len; e->zone = 1; e->trap = trap; e->ts = z.t0; e->dur = w_now() - z.t0; e->value = W_IS(0);
    t = w_total_of(z.name, z.len, 1);
    t->n = W_ADDW_S(t->n, W_IS(1));
}
void w_ze(void) { w_zend(0); }
void w_count(w_u32 off, w_u32 len, w_i64 v) {
    w_total *t = w_total_of(W_SD + 96 + off, len, 0);
    w_event *e;
    t->n = W_ADDW_S(t->n, v);
    w_ev = (w_event *)w_grow(w_ev, &w_cev, w_nev + 1, sizeof(w_event));
    e = &w_ev[w_nev++];
    e->name = W_SD + 96 + off; e->len = len; e->zone = 0; e->trap = 0; e->ts = w_now(); e->dur = 0; e->value = t->n;
}
static void w_close_zones(int trap) { while (w_noz > 0) w_zend(trap); }
static int w_line_cmp(const void *a, const void *b) {
    const w_buf *x = (const w_buf *)a, *y = (const w_buf *)b;
    size_t n = x->n < y->n ? x->n : y->n;
    int c = n ? memcmp(x->p, y->p, n) : 0;
    if (c != 0) return c;
    return x->n < y->n ? -1 : x->n > y->n ? 1 : 0;
}
static void w_json_str(w_buf *o, const unsigned char *s, w_u32 n) {
    w_u32 i;
    static const char hex[] = "0123456789abcdef";
    w_putc(o, '"');
    for (i = 0; i < n; i++) {
        unsigned char c = s[i];
        if (c == '"' || c == '\\') { w_putc(o, '\\'); w_putc(o, c); }
        else if (c < 0x20) { w_puts(o, "\\u00"); w_putc(o, hex[c >> 4]); w_putc(o, hex[c & 15]); }
        else w_putc(o, c);
    }
    w_putc(o, '"');
}
static void w_json_us(w_buf *o, double ns) {
    char t[64];
    sprintf(t, "%.3f", ns / 1000.0);
    w_puts(o, t);
}
static void w_write_file(const char *path, w_buf *b) {
    FILE *f = fopen(path, "wb");
    if (!f) return;
    if (b->n) fwrite(b->p, 1, b->n, f);
    fclose(f);
}
static void w_instr_out(void) {
    w_buf o;
    size_t i;
    const char *trace = W_TRACE_PATH, *summary = W_SUMMARY_PATH;
    if (trace[0] == 0 && summary[0] == 0) trace = "w-trace.json";
    if (trace[0] != 0) {
        memset(&o, 0, sizeof o);
        w_puts(&o, "{\"traceEvents\": [\n");
        w_puts(&o, "  {\"name\": \"thread_name\", \"ph\": \"M\", \"pid\": 1, \"tid\": 1, \"args\": {\"name\": \"main\"}}");
        for (i = 0; i < w_nev; i++) {
            w_event *e = &w_ev[i];
            w_puts(&o, ",\n  {\"name\": ");
            w_json_str(&o, e->name, e->len);
            if (e->zone) {
                w_puts(&o, ", \"ph\": \"X\", \"ts\": "); w_json_us(&o, e->ts);
                w_puts(&o, ", \"dur\": "); w_json_us(&o, e->dur);
                w_puts(&o, ", \"pid\": 1, \"tid\": 1");
                if (e->trap) w_puts(&o, ", \"args\": {\"trap\": true}");
                w_puts(&o, "}");
            } else {
                w_puts(&o, ", \"ph\": \"C\", \"ts\": "); w_json_us(&o, e->ts);
                w_puts(&o, ", \"pid\": 1, \"tid\": 1, \"args\": {\"value\": ");
                w_put_i(&o, e->value);
                w_puts(&o, "}}");
            }
        }
        w_puts(&o, "\n]}\n");
        w_write_file(trace, &o);
        free(o.p);
    }
    if (summary[0] != 0) {
        w_buf *lines = (w_buf *)calloc(w_ntot + 1, sizeof(w_buf));
        if (!lines) w_oom();
        for (i = 0; i < w_ntot; i++) {
            w_puts(&lines[i], w_tot[i].zone ? "zone " : "count ");
            w_put(&lines[i], w_tot[i].name, w_tot[i].len);
            w_putc(&lines[i], ' ');
            w_put_i(&lines[i], w_tot[i].n);
            w_putc(&lines[i], '\n');
        }
        qsort(lines, w_ntot, sizeof(w_buf), w_line_cmp);
        memset(&o, 0, sizeof o);
        for (i = 0; i < w_ntot; i++) { w_put(&o, lines[i].p, lines[i].n); free(lines[i].p); }
        free(lines);
        if (summary[0] == '-' && summary[1] == 0) {
            if (o.n) fwrite(o.p, 1, o.n, stderr);
            fflush(stderr);
        } else {
            w_write_file(summary, &o);
        }
        free(o.p);
    }
}
#else
void w_zb(w_u32 off, w_u32 len) { (void)off; (void)len; }
void w_ze(void) { }
void w_count(w_u32 off, w_u32 len, w_i64 v) { (void)off; (void)len; (void)v; }
#endif

/* ---- traps (spec §17.2) ---- */
static w_buf w_rep;                 /* the report being built */
static w_buf w_msg;                 /* message of w_trap_msg */
#if W_TEST
static jmp_buf w_test_jb;
static int w_in_test;
static w_buf w_tout;                /* per test: report, leaks */
#endif
static void w_site_loc(w_buf *b, w_u32 k) { w_put_tx(b, w_sites[k].loc, w_sites[k].locn); }
static void w_rep_begin(const unsigned char *kind, size_t kn) {
    w_rep.n = 0;
    w_puts(&w_rep, "trap: ");
    w_put(&w_rep, kind, kn);
    w_puts(&w_rep, ": ");
}
static void w_rep_kind(w_u32 k) { w_rep_begin(w_tx + w_sites[k].kind, w_sites[k].kindn); }
static void w_rep_kinds(const char *s) { w_rep_begin((const unsigned char *)s, strlen(s)); }
static void w_flush_all(void) { fflush(stdout); fflush(stderr); }
W_NORET static void w_deliver(void) {
#if W_INSTR
    w_close_zones(1);
#endif
#if W_TEST
    if (w_in_test) {
        w_put(&w_tout, w_rep.p, w_rep.n);
        longjmp(w_test_jb, 1);
    }
#endif
    fflush(stdout);
    if (w_rep.n) fwrite(w_rep.p, 1, w_rep.n, stderr);
    fflush(stderr);
#if W_INSTR
    w_instr_out();
#endif
    abort();
}
W_NORET static void w_rep_end(w_u32 k, w_u32 cs) {
    w_putc(&w_rep, '\n');
    if (k != 0 && w_sites[k].locn > 0) {
        w_puts(&w_rep, "  at ");
        w_site_loc(&w_rep, k);
        w_puts(&w_rep, " in ");
        w_put_tx(&w_rep, w_sites[k].fn, w_sites[k].fnn);
        w_putc(&w_rep, '\n');
        if (w_sites[k].condn > 0) {
            w_puts(&w_rep, "  condition: ");
            w_put_tx(&w_rep, w_sites[k].cond, w_sites[k].condn);
            w_putc(&w_rep, '\n');
        }
        if (cs != 0 && w_sites[cs].locn > 0) {
            w_puts(&w_rep, "  called from ");
            w_site_loc(&w_rep, cs);
            w_putc(&w_rep, '\n');
        }
    }
    w_deliver();
}
void w_trap(w_u32 k, w_u32 moff, w_u32 mlen) {
    w_rep_kind(k);
    w_put_tx(&w_rep, moff, mlen);
    w_rep_end(k, 0);
}
void w_trap_cs(w_u32 k, w_u32 moff, w_u32 mlen, w_u32 cs) {
    w_rep_kind(k);
    w_put_tx(&w_rep, moff, mlen);
    w_rep_end(k, cs);
}
static void w_put_k(w_buf *b, w_u64 x, int sgn) { if (sgn) w_put_i(b, W_U2S(x)); else w_put_u(b, x); }
void w_trap_bounds(w_u32 k, w_u64 i, int sgn, w_u64 n) {
    w_rep_kinds("bounds");
    w_puts(&w_rep, "index ");
    w_put_k(&w_rep, i, sgn);
    w_puts(&w_rep, " out of range for length ");
    w_put_u(&w_rep, n);
    w_rep_end(k, 0);
}
void w_trap_slice(w_u32 k, w_u64 lo, w_u64 hi, w_u64 n) {
    w_rep_kinds("bounds");
    w_puts(&w_rep, "slice ");
    w_put_i(&w_rep, W_U2S(lo));
    w_puts(&w_rep, "..");
    w_put_i(&w_rep, W_U2S(hi));
    w_puts(&w_rep, " out of range for length ");
    w_put_u(&w_rep, n);
    w_rep_end(k, 0);
}
void w_trap_strb(w_u32 k, w_u64 i) {
    w_rep_kinds("string boundary");
    w_puts(&w_rep, "index ");
    w_put_u(&w_rep, i);
    w_puts(&w_rep, " is not on a code point boundary");
    w_rep_end(k, 0);
}
void w_trap_stale(w_u32 k, const unsigned char *h, w_u32 gen) {
    w_u32 flags = w_hflags(h), hg = w_hgen(h);
    if (flags & W_F_POISON) {
        w_rep_kinds("poison");
        w_puts(&w_rep, "access through a poison reference");
        w_rep_end(k, 0);
    }
    w_rep_kinds("stale");
    w_puts(&w_rep, "reference expects generation ");
    w_put_u(&w_rep, W_IU(gen));
    if (flags & W_F_STATIC) w_puts(&w_rep, ", static header has generation ");
    else if (flags & W_F_FRAME) w_puts(&w_rep, ", frame header has generation ");
    else w_puts(&w_rep, ", heap header has generation ");
    w_put_u(&w_rep, W_IU(hg));
    if (flags & W_F_FRAME) w_puts(&w_rep, " (the local's frame has ended)");
    else if (hg == W_RETIRED && !(flags & W_F_STATIC)) w_puts(&w_rep, " (retired)");
    w_rep_end(k, 0);
}
void w_trap_shift(w_u32 k, w_u64 n, int sgn, w_u32 toff, w_u32 tlen) {
    w_rep_kinds("shift");
    w_puts(&w_rep, "shift count ");
    w_put_k(&w_rep, n, sgn);
    w_puts(&w_rep, " is out of range for ");
    w_put_tx(&w_rep, toff, tlen);
    w_rep_end(k, 0);
}
void w_trap_cast(w_u32 k, w_u64 v, int sgn, int why, w_u32 toff, w_u32 tlen) {
    w_rep_kinds("cast");
    w_put_k(&w_rep, v, sgn);
    if (why == 0) { w_puts(&w_rep, " does not fit in "); w_put_tx(&w_rep, toff, tlen); }
    else if (why == 1) { w_puts(&w_rep, " is not a value of enum "); w_put_tx(&w_rep, toff, tlen); }
    else w_puts(&w_rep, " is not a Unicode scalar value");
    w_rep_end(k, 0);
}
void w_trap_fcast(w_u32 k, double v, int bits, int nan, w_u32 toff, w_u32 tlen) {
    char t[48];
    w_rep_kinds("cast");
    if (nan) {
        w_puts(&w_rep, "NaN cannot be converted to ");
    } else {
        w_put(&w_rep, t, (size_t)w_fmt_float(v, bits, t));
        w_puts(&w_rep, " is out of range for ");
    }
    w_put_tx(&w_rep, toff, tlen);
    w_rep_end(k, 0);
}
static void w_put_tid(w_buf *b, w_u32 tid) {
    if (tid == W_HOST_TID) w_puts(b, "host");
    else if (tid < W_NTNAMES) w_put(b, W_SD + 96 + w_tname[tid][0], w_tname[tid][1]);
    else w_puts(b, "<unknown type>");
}
void w_trap_any(w_u32 k, w_u32 have, w_u32 want) {
    w_rep_kinds("any type");
    w_puts(&w_rep, "any holds ");
    w_put_tid(&w_rep, have);
    w_puts(&w_rep, ", not ");
    w_put_tid(&w_rep, want);
    w_rep_end(k, 0);
}
void w_trap_msg(w_u32 k) {
    w_rep_kind(k);
    w_put(&w_rep, w_msg.p, w_msg.n);
    w_msg.n = 0;
    w_rep_end(k, 0);
}
void w_trap_res(w_u32 k, int frame) {
    if (frame) {
        w_rep_kinds("frame region");
        w_puts(&w_rep, "the frame region (64 MiB of boxes) is exhausted");
    } else {
        w_rep_kinds("stack overflow");
        w_puts(&w_rep, "the call stack budget is exhausted");
    }
    w_rep_end(k, 0);
}
void w_trap_invalid(w_u32 k) {
    w_rep_kinds("invalid access");
    w_puts(&w_rep, "memory outside every allocation was accessed");
    w_rep_end(k, 0);
}
void w_unreachable(w_u32 k) {
    w_rep_kinds("internal error");
    w_puts(&w_rep, "unreachable code was executed");
    w_rep_end(k, 0);
}
void w_poison_fn(void) {
    w_rep_kinds("poison");
    w_puts(&w_rep, "call of a poison function");
    w_rep_end(w_cs, 0);
}
W_NORET static void w_trap_badfree(w_u32 k, const char *m, int gen, w_u32 g) W_COLD;
static void w_trap_badfree(w_u32 k, const char *m, int gen, w_u32 g) {
    w_rep_kinds("bad free");
    w_puts(&w_rep, m);
    if (gen) { w_put_u(&w_rep, W_IU(g)); w_puts(&w_rep, " is no longer live)"); }
    w_rep_end(k, 0);
}
/* message arguments (trap.format.values) */
void w_mb_t(w_u32 off, w_u32 len) { w_put_tx(&w_msg, off, len); }
void w_mb_s(w_slice s) { if (!W_ISZ(s.len)) w_put(&w_msg, s.addr, W_IDX(s.len)); }
void w_mb_i(w_i64 x) { w_put_i(&w_msg, x); }
void w_mb_u(w_u64 x) { w_put_u(&w_msg, x); }
void w_mb_f(double x, int bits) { char t[48]; w_put(&w_msg, t, (size_t)w_fmt_float(x, bits, t)); }
void w_mb_b(int b) { w_puts(&w_msg, b ? "true" : "false"); }
static int w_utf8_enc(w_u32 c, unsigned char *o) {
    if (c < 0x80) { o[0] = (unsigned char)c; return 1; }
    if (c < 0x800) { o[0] = (unsigned char)(0xC0 | (c >> 6)); o[1] = (unsigned char)(0x80 | (c & 0x3F)); return 2; }
    if (c < 0x10000) {
        o[0] = (unsigned char)(0xE0 | (c >> 12)); o[1] = (unsigned char)(0x80 | ((c >> 6) & 0x3F));
        o[2] = (unsigned char)(0x80 | (c & 0x3F)); return 3;
    }
    o[0] = (unsigned char)(0xF0 | (c >> 18)); o[1] = (unsigned char)(0x80 | ((c >> 12) & 0x3F));
    o[2] = (unsigned char)(0x80 | ((c >> 6) & 0x3F)); o[3] = (unsigned char)(0x80 | (c & 0x3F));
    return 4;
}
void w_mb_r(w_u32 r) { unsigned char t[4]; w_put(&w_msg, t, (size_t)w_utf8_enc(r, t)); }
void w_mb_e(w_u32 e) { w_slice s = w_error_name(e, 0); w_mb_s(s); }

/* ---- intrinsics ---- */
int w_streq(w_slice a, w_slice b, w_u32 k) {
    W_CHKGEN(k, a);
    W_CHKGEN(k, b);
    return memcmp(a.addr, b.addr, W_IDX(a.len)) == 0;
}
w_u32 w_utf8_dec(w_slice s, w_u64 i, w_i64 *size) {
    size_t n = W_IDX(s.len), at = W_IDX(i);
    const unsigned char *b = s.addr;
    w_u32 c, v;
    int need = 1, k;
    c = b[at];
    if (c < 0x80) { *size = W_IS(1); return c; }
    v = c & 0x1F;
    if (c >= 0xF0) { need = 3; v = c & 0x07; }
    else if (c >= 0xE0) { need = 2; v = c & 0x0F; }
    for (k = 1; k <= need; k++) {
        if (at + (size_t)k >= n) { *size = W_IS(1); return 0xFFFD; }
        v = (v << 6) | ((w_u32)b[at + (size_t)k] & 0x3F);
    }
    *size = W_IS(need + 1);
    return v;
}
w_i64 w_fmt_f64(w_slice buf, double x, w_u32 k) {
    char t[48];
    int n = w_fmt_float(x, 64, t);
    if (!W_ISZ(buf.len)) W_CHKGEN(k, buf);
    if (W_LT_U(buf.len, W_IU((w_u32)n))) w_trap_invalid(k);
    memcpy(buf.addr, t, (size_t)n);
    return W_IS(n);
}

/* ---- the heap (core.alloc.runtime, design.md §13.1) ----
 * Every block is one malloc: [meta 64][header 16][payload].  Size classes
 * of 16 bytes up to 2 KiB, then powers of two; a freed block keeps its
 * header (with the bumped generation) and is reused from its class's free
 * list; over-aligned blocks are never reused. */
typedef struct w_blk {
    struct w_blk *prev, *next;
    unsigned char *payload;
    size_t cap;
    unsigned long seq;
    size_t req;
    w_u32 site, owner, cls, live;
} w_blk;
#define W_META 64
#define W_NCLS 152
#define W_NOCLS 0xFFFFU
typedef char w_check_meta[sizeof(w_blk) <= W_META ? 1 : -1];
static w_blk *w_freel[W_NCLS];
static w_blk *w_live_first, *w_live_last;     /* live blocks of the test allocator */
static unsigned long w_seq;
static unsigned char **w_hs;                  /* every block header ever made (free checks) */
static size_t w_hs_cap, w_hs_n;
static size_t w_hs_hash(const unsigned char *h) { return ((size_t)h >> 4) * 2654435761U; }
static void w_hs_add(unsigned char *h) {
    size_t i, m;
    if (2 * (w_hs_n + 1) > w_hs_cap) {
        unsigned char **old = w_hs;
        size_t oc = w_hs_cap, j;
        w_hs_cap = oc ? oc * 2 : 1024;
        w_hs = (unsigned char **)calloc(w_hs_cap, sizeof(unsigned char *));
        if (!w_hs) w_oom();
        for (j = 0; j < oc; j++) {
            if (old[j]) {
                m = w_hs_cap - 1;
                i = w_hs_hash(old[j]) & m;
                while (w_hs[i]) i = (i + 1) & m;
                w_hs[i] = old[j];
            }
        }
        free(old);
    }
    m = w_hs_cap - 1;
    i = w_hs_hash(h) & m;
    while (w_hs[i]) i = (i + 1) & m;
    w_hs[i] = h;
    w_hs_n++;
}
static int w_hs_has(const unsigned char *h) {
    size_t i, m;
    if (w_hs_cap == 0) return 0;
    m = w_hs_cap - 1;
    i = w_hs_hash(h) & m;
    while (w_hs[i]) {
        if (w_hs[i] == h) return 1;
        i = (i + 1) & m;
    }
    return 0;
}
static w_blk *w_meta(unsigned char *h) { return (w_blk *)(void *)(h - W_META); }
static unsigned w_class(size_t n, size_t *cap) {
    unsigned c = 128;
    size_t s = 4096;
    if (n <= 2048) {
        *cap = n == 0 ? 16 : (n + 15) & ~(size_t)15;
        return (unsigned)(*cap / 16 - 1);
    }
    while (s < n) { s *= 2; c++; }
    *cap = s;
    return c;
}
/* a block of size bytes aligned to al (power of two <= 4096); 0 when out of memory */
static w_blk *w_heap_alloc(size_t size, size_t al, w_u32 owner) {
    w_blk *b;
    unsigned char *base, *h;
    size_t cap;
    unsigned c = W_NOCLS;
    if (size > (size_t)0xFFFFFFFFUL - 17 - al) return 0;
    if (al <= 16) {
        c = w_class(size, &cap);
        b = w_freel[c];
        if (b) {
            w_freel[c] = b->next;
            h = (unsigned char *)b + W_META;
            goto found;
        }
        base = (unsigned char *)malloc(W_META + 16 + cap);
        if (!base) return 0;
        b = (w_blk *)(void *)base;
        h = base + W_META;
        b->payload = h + 16;
        b->cap = cap;
    } else {
        base = (unsigned char *)malloc(W_META + 16 + al + size);
        if (!base) return 0;
        b = (w_blk *)(void *)base;
        h = base + W_META;
        b->payload = h + 16 + ((al - ((size_t)(h + 16) & (al - 1))) & (al - 1));
        b->cap = 0;
    }
    w_hset(h, 1, 0, 0);
    w_hs_add(h);
found:
    b->cls = c;
    b->owner = owner;
    b->live = 1;
    b->seq = w_seq++;
    b->req = size;
    b->site = w_us;
    b->prev = b->next = 0;
    {
        w_u32 g = w_hgen(h);
        w_hset(h, g, 0, (size_t)(b->payload - h - 16) + size);
    }
    if (owner == 2) {
        b->prev = w_live_last;
        if (w_live_last) w_live_last->next = b; else w_live_first = b;
        w_live_last = b;
    }
    return b;
}
static void w_heap_free(w_blk *b) {
    unsigned char *h = (unsigned char *)b + W_META;
    w_u32 g = w_hgen(h);
    if (g != W_RETIRED) g++;
    memcpy(h, &g, 4);
    b->live = 0;
    if (b->owner == 2) {
        if (b->prev) b->prev->next = b->next; else w_live_first = b->next;
        if (b->next) b->next->prev = b->prev; else w_live_last = b->prev;
    }
    b->prev = b->next = 0;
    if (g != W_RETIRED && b->cls != W_NOCLS) {
        b->next = w_freel[b->cls];
        w_freel[b->cls] = b;
    }
}

/* ---- the frame region (spec §14.6, design.md §3.3) ---- */
#define W_FR_DEPTH 65536
#define W_FR_POOL (W_FR_DEPTH + 1024)
#define W_FR_BOXES ((size_t)64 * 1024 * 1024)
static unsigned char *w_fr_mem, *w_fr_bsp, *w_fr_box0, *w_fr_end;
static unsigned char **w_fr_slot, **w_fr_saved;
static size_t w_fr_d, w_fr_spare;
static void w_frame_init(void) {
    size_t i;
    w_fr_mem = (unsigned char *)calloc(1, (size_t)W_FR_POOL * 16 + W_FR_BOXES);
    w_fr_slot = (unsigned char **)calloc(W_FR_DEPTH + 1, sizeof(unsigned char *));
    w_fr_saved = (unsigned char **)calloc(W_FR_DEPTH + 1, sizeof(unsigned char *));
    if (!w_fr_mem || !w_fr_slot || !w_fr_saved) w_oom();
    for (i = 0; i <= W_FR_DEPTH; i++) w_fr_slot[i] = w_fr_mem + 16 * i;
    w_fr_spare = W_FR_DEPTH + 1;
    w_fr_box0 = w_fr_mem + (size_t)W_FR_POOL * 16;
    w_fr_end = w_fr_box0 + W_FR_BOXES;
    w_fr_bsp = w_fr_box0;
    w_fr_d = 0;
}
w_rawptr w_frame_enter(size_t n, w_u32 cs) {
    unsigned char *base = w_fr_box0 + (((size_t)(w_fr_bsp - w_fr_box0) + 15) & ~(size_t)15), *h;
    if (n > (size_t)(w_fr_end - base) || w_fr_d >= W_FR_DEPTH) w_trap_res(cs, 1);
    h = w_fr_slot[++w_fr_d];
    if (w_hflags(h) == 0) w_hset(h, 1, W_F_FRAME, (size_t)(w_fr_end - h - 16));
    w_fr_saved[w_fr_d] = w_fr_bsp;
    w_fr_bsp = base + n;
    w_fr_g = w_hgen(h);
    w_fr_h = (w_u32)(base - h);
    return base;
}
void w_frame_exit(void) {
    unsigned char *h = w_fr_slot[w_fr_d];
    w_u32 g = w_hgen(h) + 1;
    memcpy(h, &g, 4);
    if (g == W_RETIRED) {
        if (w_fr_spare >= W_FR_POOL) w_trap_res(0, 1);
        w_fr_slot[w_fr_d] = w_fr_mem + 16 * w_fr_spare++;
    }
    w_fr_bsp = w_fr_saved[w_fr_d];
    w_fr_d--;
}
#if W_TEST
static void w_frame_reset(void) { while (w_fr_d > 0) w_frame_exit(); w_fr_bsp = w_fr_box0; }
#endif

/* ---- host objects (the System, capability data, args, env results) ---- */
static unsigned char *w_host_chunk, *w_host_top, *w_host_lim;
static w_rawptr w_host_alloc(size_t n, w_u32 *hoff) {
    unsigned char *p;
    n = (n + 7) & ~(size_t)7;
    if (!w_host_chunk || n > (size_t)(w_host_lim - w_host_top)) {
        size_t cap = n > 65536 ? n : 65536;
        w_host_chunk = (unsigned char *)calloc(1, 16 + cap);
        if (!w_host_chunk) w_oom();
        w_hset(w_host_chunk, 0, W_F_STATIC, cap);
        w_host_top = w_host_chunk + 16;
        w_host_lim = w_host_top + cap;
    }
    p = w_host_top;
    w_host_top += n;
    *hoff = (w_u32)(p - w_host_chunk);
    return p;
}
static w_ref w_host_ref(size_t n) {
    w_ref r;
    r.addr = w_host_alloc(n, &r.hoff);
    r.gen = 0;
    return r;
}
static w_slice w_host_string(const unsigned char *s, size_t n) {
    w_slice r;
    memset(&r, 0, sizeof r);
    if (n == 0) return r;
    r.addr = w_host_alloc(n, &r.hoff);
    memcpy(r.addr, s, n);
    r.len = W_SZ(n);
    return r;
}
/* host object kinds */
#define W_O_ALLOC 1
#define W_O_STDIN 2
#define W_O_OUT 3
#define W_O_FS 4
#define W_O_CLOCK 5
#define W_O_PROCESS 6
static w_u32 w_obj_arg(w_any d) { w_u32 a; memcpy(&a, d.addr + 4, 4); return a; }

/* the bytes of a slice passed to the runtime (generation-checked when non-empty) */
static unsigned char *w_bytes(w_slice s) {
    if (W_ISZ(s.len)) return 0;
    W_CHKGEN(w_cs, s);
    return s.addr;
}
/* a NUL-terminated copy (0: the bytes contain a NUL) */
static char *w_cstr(w_slice s) {
    size_t n = W_IDX(s.len);
    unsigned char *b = w_bytes(s);
    char *c = (char *)malloc(n + 1);
    if (!c) w_oom();
    if (n) memcpy(c, b, n);
    c[n] = 0;
    if (strlen(c) != n) { free(c); return 0; }
    return c;
}
static w_u32 w_err(int k) { return w_errs[k]; }
#define W_E_OOM 0
#define W_E_NOTFOUND 1
#define W_E_EXISTS 2
#define W_E_PERM 3
#define W_E_ISDIR 4
#define W_E_NOTDIR 5
#define W_E_INVAL 6
#define W_E_UTF8 7
#define W_E_IO 8
#define W_E_UNSUP 9
static w_u32 w_errno_err(int e) {
#ifdef ENOENT
    if (e == ENOENT) return w_err(W_E_NOTFOUND);
#endif
#ifdef EACCES
    if (e == EACCES) return w_err(W_E_PERM);
#endif
#ifdef EPERM
    if (e == EPERM) return w_err(W_E_PERM);
#endif
#ifdef EISDIR
    if (e == EISDIR) return w_err(W_E_ISDIR);
#endif
#ifdef ENOTDIR
    if (e == ENOTDIR) return w_err(W_E_NOTDIR);
#endif
#ifdef EEXIST
    if (e == EEXIST) return w_err(W_E_EXISTS);
#endif
#ifdef EINVAL
    if (e == EINVAL) return w_err(W_E_INVAL);
#endif
#ifdef ENOMEM
    if (e == ENOMEM) return w_err(W_E_OOM);
#endif
    return w_err(W_E_IO);
}

/* Allocator */
w_Block w_rt_alloc(w_any data, w_i64 size, w_i64 align, w_u32 *err) {
    w_Block r;
    w_blk *b;
    memset(&r, 0, sizeof r);
    if (W_LE_S(align, W_IS(0)) || W_GT_S(align, W_IS(4096)) || !W_ISZ(W_AND(align, W_SUBW_S(align, W_IS(1)))) ||
        W_ISNEG(size)) {
        *err = w_err(W_E_INVAL);
        return r;
    }
    if (W_GT_S(size, W_KS(0, 0xFFFFFFFFU))) { *err = w_err(W_E_OOM); return r; }
    b = w_heap_alloc(W_IDX(size), W_IDX(align), w_obj_arg(data));
    if (!b) { *err = w_err(W_E_OOM); return r; }
    r.addr = b->payload;
    r.header = (unsigned char *)b + W_META;
    r.size = size;
    *err = 0;
    return r;
}
void w_rt_free(w_any data, w_Block blk) {
    unsigned char *h = blk.header;
    w_u32 k = w_cs, flags = w_hflags(h);
    w_blk *b;
    if (flags & W_F_STATIC) w_trap_badfree(k, "free of static data", 0, 0);
    if (flags & W_F_FRAME) w_trap_badfree(k, "free of a reference to a local (frame header)", 0, 0);
    if (!w_hs_has(h)) w_trap_badfree(k, "free of a block this allocator did not allocate", 0, 0);
    b = w_meta(h);
    if (!b->live) w_trap_badfree(k, "double free (header generation ", 1, w_hgen(h));
    if (b->owner != w_obj_arg(data)) w_trap_badfree(k, "free of a block this allocator did not allocate", 0, 0);
    if (blk.addr != b->payload) w_trap_badfree(k, "free of a reference that is not the start of its allocation", 0, 0);
    w_heap_free(b);
}

/* Reader, Writer */
#if W_TEST
static w_buf w_capt;                /* captured output of the current test */
#endif
w_i64 w_rt_read(w_any data, w_slice buf, w_u32 *err) {
    size_t n = W_IDX(buf.len), got;
    unsigned char *p = w_bytes(buf);
    (void)data;
    *err = 0;
    if (n == 0) return W_IS(0);
    got = fread(p, 1, n, stdin);
    if (got == 0 && ferror(stdin)) { clearerr(stdin); *err = w_err(W_E_IO); }
    return W_PDS((ptrdiff_t)got);
}
static w_u32 w_out(w_any data, w_slice s) {
    size_t n = W_IDX(s.len);
    unsigned char *p = w_bytes(s);
    w_u32 arg = w_obj_arg(data);
    if (n == 0) return 0;
#if W_TEST
    if (arg == 2) { w_put(&w_capt, p, n); return 0; }
#endif
    if (arg == 1) {
        /* stderr after what stdout holds (trap.path.flush: a w1 run
         * trap report follows the program's output in a shared pipe) */
        int bad;
        fflush(stdout);
        bad = fwrite(p, 1, n, stderr) != n;
        fflush(stderr);
        return bad ? w_err(W_E_IO) : 0;
    }
    if (fwrite(p, 1, n, stdout) != n) return w_err(W_E_IO);
    return 0;
}
w_u32 w_rt_write(w_any data, w_slice b) { return w_out(data, b); }
w_u32 w_rt_write_str(w_any data, w_slice s) { return w_out(data, s); }

/* Fs */
static FILE **w_files;
static size_t w_nfiles;
static FILE *w_file(w_File f) {
    size_t h = W_IDX(f.handle);
    if (W_ISZ(f.handle) || W_GT_U(f.handle, W_SZ(w_nfiles)) || !w_files[h - 1]) return 0;
    return w_files[h - 1];
}
w_File w_rt_open(w_any data, w_slice path, w_u32 mode, w_u32 *err) {
    w_File r;
    char *p = w_cstr(path);
    FILE *f;
    size_t i;
    (void)data;
    r.handle = W_IU(0);
    if (!p || mode > 3) { free(p); *err = w_err(W_E_INVAL); return r; }
    errno = 0;
    f = fopen(p, mode == 0 ? "rb" : mode == 2 ? "ab" : "wb");
    if (!f) { *err = w_errno_err(errno); free(p); return r; }
#ifndef W_NO_POSIX
    {
        struct stat st;
        if (fstat(fileno(f), &st) == 0 && S_ISDIR(st.st_mode)) {
            fclose(f);
            free(p);
            *err = w_err(W_E_ISDIR);
            return r;
        }
        /* core.fs.executable: executable by everyone who may read it */
        if (mode == 3 && fstat(fileno(f), &st) == 0)
            (void)fchmod(fileno(f), st.st_mode | (st.st_mode & 0444) >> 2);
    }
#else
    if (mode == 0) {
        /* C89 library only: a directory opens for reading but cannot be read */
        int c;
        errno = 0;
        c = getc(f);
        if (c == EOF && ferror(f)) {
            fclose(f);
            free(p);
            *err = errno ? w_errno_err(errno) : w_err(W_E_ISDIR);
            return r;
        }
        if (c != EOF) ungetc(c, f); else clearerr(f);
    }
#endif
    free(p);
    for (i = 0; i < w_nfiles; i++) if (!w_files[i]) break;
    if (i == w_nfiles) {
        FILE **nf = (FILE **)realloc(w_files, (w_nfiles + 1) * sizeof(FILE *));
        if (!nf) w_oom();
        w_files = nf;
        w_nfiles++;
    }
    w_files[i] = f;
    r.handle = W_SZ(i + 1);
    *err = 0;
    return r;
}
w_u32 w_rt_close(w_any data, w_File fh) {
    FILE *f = w_file(fh);
    (void)data;
    if (!f) return w_err(W_E_INVAL);
    w_files[W_IDX(fh.handle) - 1] = 0;
    return fclose(f) == 0 ? 0 : w_err(W_E_IO);
}
w_i64 w_rt_fread(w_any data, w_File fh, w_slice buf, w_u32 *err) {
    FILE *f = w_file(fh);
    size_t n = W_IDX(buf.len), got;
    unsigned char *p;
    (void)data;
    *err = 0;
    if (!f) { *err = w_err(W_E_INVAL); return W_IS(0); }
    p = w_bytes(buf);
    if (n == 0) return W_IS(0);
    got = fread(p, 1, n, f);
    if (got < n && ferror(f)) { clearerr(f); *err = w_err(W_E_IO); }
    return W_PDS((ptrdiff_t)got);
}
w_u32 w_rt_fwrite(w_any data, w_File fh, w_slice b) {
    FILE *f = w_file(fh);
    size_t n = W_IDX(b.len);
    unsigned char *p;
    (void)data;
    if (!f) return w_err(W_E_INVAL);
    p = w_bytes(b);
    if (n && fwrite(p, 1, n, f) != n) return w_err(W_E_IO);
    return 0;
}
w_i64 w_rt_fsize(w_any data, w_File fh, w_u32 *err) {
    FILE *f = w_file(fh);
    long pos, end;
    (void)data;
    *err = 0;
    if (!f) { *err = w_err(W_E_INVAL); return W_IS(0); }
    fflush(f);
#ifndef W_NO_POSIX
    {
        struct stat st;
        if (fstat(fileno(f), &st) == 0) return W_PDS((ptrdiff_t)st.st_size);
    }
#endif
    pos = ftell(f);
    if (pos < 0 || fseek(f, 0, SEEK_END) != 0) { *err = w_err(W_E_IO); return W_IS(0); }
    end = ftell(f);
    fseek(f, pos, SEEK_SET);
    return W_PDS((ptrdiff_t)end);
}
w_u32 w_rt_remove(w_any data, w_slice path) {
    char *p = w_cstr(path);
    int r;
    (void)data;
    if (!p) return w_err(W_E_INVAL);
    errno = 0;
    r = remove(p);
    free(p);
    return r == 0 ? 0 : w_errno_err(errno);
}
/* calls the W allocator *a: alloc(data, size, align) */
static int w_call_alloc(w_ref a, size_t size, size_t al, w_rawptr *addr, w_rawptr *hdr) {
    w_any data;
    w_fnptr f;
    w_Block b;
    w_u32 err = 0, k = w_cs;
    W_CHKGEN(k, a);
    memcpy(&data, a.addr, sizeof data);
    memcpy(&f, a.addr + 24, sizeof f);
    if (size == 0) size = 1;
    b = ((w_Block (*)(w_any, w_i64, w_i64, w_u32 *))f)(data, W_PDS((ptrdiff_t)size), W_PDS((ptrdiff_t)al), &err);
    w_cs = k;
    if (err != 0) return 0;
    *addr = b.addr;
    *hdr = b.header;
    return 1;
}
static int w_name_cmp(const void *a, const void *b) {
    const char *x = *(const char *const *)a, *y = *(const char *const *)b;
    return strcmp(x, y);
}
static void w_add_name(char ***names, size_t *n, size_t *cap, const char *nm) {
    char *c;
    if (*n == *cap) {
        char **nn;
        *cap = *cap ? *cap * 2 : 16;
        nn = (char **)realloc(*names, *cap * sizeof(char *));
        if (!nn) w_oom();
        *names = nn;
    }
    c = (char *)malloc(strlen(nm) + 1);
    if (!c) w_oom();
    strcpy(c, nm);
    (*names)[(*n)++] = c;
}
/* the names in directory p, except . and ..; 0 or an Error */
static w_u32 w_read_dir(const char *p, char ***names, size_t *n) {
    size_t cap = 0;
#ifndef W_NO_POSIX
    DIR *d;
    struct dirent *e;
    errno = 0;
    d = opendir(p);
    if (!d) return errno ? w_errno_err(errno) : w_err(W_E_NOTFOUND);
    while ((e = readdir(d)) != 0) {
        if (strcmp(e->d_name, ".") == 0 || strcmp(e->d_name, "..") == 0) continue;
        w_add_name(names, n, &cap, e->d_name);
    }
    closedir(d);
    return 0;
#else
    /* C89 library only: run ls(1) through system() into a temporary file */
    char tmp[L_tmpnam + 1], *cmd, line[4096];
    const char *q;
    FILE *f;
    int rc;
    for (q = p; *q; q++) if (*q == '\'') return w_err(W_E_INVAL);
    if (!tmpnam(tmp)) return w_err(W_E_IO);
    cmd = (char *)malloc(strlen(p) + strlen(tmp) + 64);
    if (!cmd) w_oom();
    sprintf(cmd, "ls -1a '%s/.' > '%s' 2>/dev/null", p, tmp);
    rc = system(cmd);
    free(cmd);
    f = fopen(tmp, "r");
    if (!f) return w_err(W_E_IO);
    while (rc == 0 && fgets(line, sizeof line, f)) {
        size_t l = strlen(line);
        while (l && (line[l - 1] == '\n' || line[l - 1] == '\r')) line[--l] = 0;
        if (strcmp(line, ".") == 0 || strcmp(line, "..") == 0) continue;
        w_add_name(names, n, &cap, line);
    }
    fclose(f);
    remove(tmp);
    if (rc == 0) return 0;
    /* core.fs.errors: an existing file is not a directory */
    errno = 0;
    f = fopen(p, "rb");
    if (f) { fclose(f); return w_err(W_E_NOTDIR); }
    return errno ? w_errno_err(errno) : w_err(W_E_NOTFOUND);
#endif
}
w_slice w_rt_list(w_any data, w_ref a, w_slice path, w_u32 *err) {
    w_slice r;
    char *p = w_cstr(path), **names = 0;
    size_t n = 0, i;
    w_u32 e;
    w_rawptr arr, ah, sp, sh;
    memset(&r, 0, sizeof r);
    (void)data;
    if (!p) { *err = w_err(W_E_INVAL); return r; }
    e = w_read_dir(p, &names, &n);
    free(p);
    if (e) {
        for (i = 0; i < n; i++) free(names[i]);
        free(names);
        *err = e;
        return r;
    }
    if (n) qsort(names, n, sizeof(char *), w_name_cmp);
    *err = 0;
    if (!w_call_alloc(a, 24 * n, 8, &arr, &ah)) {
        *err = w_err(W_E_OOM);
    } else {
        for (i = 0; i < n && *err == 0; i++) {
            size_t len = strlen(names[i]);
            w_slice s;
            if (!w_call_alloc(a, len, 1, &sp, &sh)) { *err = w_err(W_E_OOM); break; }
            memcpy(sp, names[i], len);
            s.addr = sp; s.gen = w_hgen(sh); s.hoff = (w_u32)(sp - sh); s.len = W_SZ(len);
            memcpy(arr + 24 * i, &s, 24);
        }
        if (*err == 0) { r.addr = arr; r.gen = w_hgen(ah); r.hoff = (w_u32)(arr - ah); r.len = W_SZ(n); }
    }
    for (i = 0; i < n; i++) free(names[i]);
    free(names);
    return r;
}
/* Clock */
w_i64 w_rt_mono(w_any data) {
    (void)data;
#ifndef W_NO_POSIX
    {
        struct timespec ts;
        clock_gettime(CLOCK_MONOTONIC, &ts);
        return W_ADDW_S(W_MULW_S(W_PDS((ptrdiff_t)ts.tv_sec), W_IS(1000000000)), W_PDS((ptrdiff_t)ts.tv_nsec));
    }
#else
    return W_F2S((double)clock() * (1e9 / CLOCKS_PER_SEC));
#endif
}
w_i64 w_rt_wall(w_any data) {
    (void)data;
#ifndef W_NO_POSIX
    {
        struct timespec ts;
        clock_gettime(CLOCK_REALTIME, &ts);
        return W_ADDW_S(W_MULW_S(W_PDS((ptrdiff_t)ts.tv_sec), W_IS(1000000000)), W_PDS((ptrdiff_t)ts.tv_nsec));
    }
#else
    return W_MULW_S(W_F2S((double)time(0)), W_IS(1000000000));
#endif
}
/* Process */
w_slice w_rt_env(w_any data, w_slice name) {
    w_slice r;
    char *p = w_cstr(name), *v;
    (void)data;
    memset(&r, 0, sizeof r);
    r.len = W_KU(0xFFFFFFFFU, 0xFFFFFFFFU);
    if (!p) return r;
    v = getenv(p);
    free(p);
    if (!v) return r;
    return w_host_string((const unsigned char *)v, strlen(v));
}

/* the System (spec §18.2): args, then the seven capability references */
/* ---- Fs error details (spec 10.5, core.fs.detail) ----
 * ds is the caller's std/core.FsDetail slot {op u32 @0, path string @8,
 * os int @32} or 0; os is errno. */
static void w_fs_detail(unsigned char *ds, w_u32 err, w_u32 op, const w_slice *path) {
    w_i64 os = W_IS(errno);
    if (!ds || err == 0) return;
    memset(ds, 0, 40);
    memcpy(ds, &op, 4);
    if (path) memcpy(ds + 8, path, 24);
    memcpy(ds + 32, &os, 8);
}
static w_File w_rtd_open(w_any data, w_slice path, w_u32 mode, w_u32 *err, unsigned char *ds) {
    w_File r;
    errno = 0;
    r = w_rt_open(data, path, mode, err);
    w_fs_detail(ds, *err, 0, &path);
    return r;
}
static w_u32 w_rtd_close(w_any data, w_File fh, unsigned char *ds) {
    w_u32 e;
    errno = 0;
    e = w_rt_close(data, fh);
    w_fs_detail(ds, e, 1, 0);
    return e;
}
static w_i64 w_rtd_fread(w_any data, w_File fh, w_slice buf, w_u32 *err, unsigned char *ds) {
    w_i64 n;
    errno = 0;
    n = w_rt_fread(data, fh, buf, err);
    w_fs_detail(ds, *err, 2, 0);
    return n;
}
static w_u32 w_rtd_fwrite(w_any data, w_File fh, w_slice b, unsigned char *ds) {
    w_u32 e;
    errno = 0;
    e = w_rt_fwrite(data, fh, b);
    w_fs_detail(ds, e, 3, 0);
    return e;
}
static w_i64 w_rtd_fsize(w_any data, w_File fh, w_u32 *err, unsigned char *ds) {
    w_i64 n;
    errno = 0;
    n = w_rt_fsize(data, fh, err);
    w_fs_detail(ds, *err, 4, 0);
    return n;
}
static w_u32 w_rtd_remove(w_any data, w_slice path, unsigned char *ds) {
    w_u32 e;
    errno = 0;
    e = w_rt_remove(data, path);
    w_fs_detail(ds, e, 5, &path);
    return e;
}
static w_slice w_rtd_list(w_any data, w_ref a, w_slice path, w_u32 *err, unsigned char *ds) {
    w_slice r;
    errno = 0;
    r = w_rt_list(data, a, path, err);
    w_fs_detail(ds, *err, 6, &path);
    return r;
}
static w_any w_host_obj(w_u32 kind, w_u32 arg) {
    w_any d;
    d.addr = w_host_alloc(8, &d.hoff);
    memcpy(d.addr, &kind, 4);
    memcpy(d.addr + 4, &arg, 4);
    d.gen = 0;
    d.tid = W_HOST_TID;
    d.pad = 0;
    return d;
}
static w_ref w_cap(size_t size, w_any obj, w_fnptr *fns, int n) {
    w_ref r = w_host_ref(size);
    int i;
    memcpy(r.addr, &obj, 24);
    for (i = 0; i < n; i++) memcpy(r.addr + 24 + 8 * i, &fns[i], 8);
    return r;
}
static w_ref w_make_system(int testing, int argc, char **argv) {
    w_ref s = w_host_ref(136), c;
    w_fnptr f[7];
    int i;
    if (argc > 0) {
        w_slice args;
        args.addr = w_host_alloc(24 * (size_t)argc, &args.hoff);
        args.gen = 0;
        args.len = W_SZ((size_t)argc);
        for (i = 0; i < argc; i++) {
            w_slice a = w_host_string((const unsigned char *)argv[i], strlen(argv[i]));
            memcpy(args.addr + 24 * i, &a, 24);
        }
        memcpy(s.addr, &args, 24);
    }
    f[0] = (w_fnptr)w_rt_alloc; f[1] = (w_fnptr)w_rt_free;
    c = w_cap(48, w_host_obj(W_O_ALLOC, testing ? 2 : 1), f, 2);     /* resize stays none */
    memcpy(s.addr + 24, &c, 16);
    f[0] = (w_fnptr)w_rt_read;
    c = w_cap(32, w_host_obj(W_O_STDIN, 0), f, 1);
    memcpy(s.addr + 40, &c, 16);
    f[0] = (w_fnptr)w_rt_write; f[1] = (w_fnptr)w_rt_write_str;
    c = w_cap(40, w_host_obj(W_O_OUT, testing ? 2 : 0), f, 2);
    memcpy(s.addr + 56, &c, 16);
    c = w_cap(40, w_host_obj(W_O_OUT, testing ? 2 : 1), f, 2);
    memcpy(s.addr + 72, &c, 16);
    f[0] = (w_fnptr)w_rtd_open; f[1] = (w_fnptr)w_rtd_close; f[2] = (w_fnptr)w_rtd_fread; f[3] = (w_fnptr)w_rtd_fwrite;
    f[4] = (w_fnptr)w_rtd_fsize; f[5] = (w_fnptr)w_rtd_remove; f[6] = (w_fnptr)w_rtd_list;
    c = w_cap(80, w_host_obj(W_O_FS, 0), f, 7);
    memcpy(s.addr + 88, &c, 16);
    f[0] = (w_fnptr)w_rt_mono; f[1] = (w_fnptr)w_rt_wall;
    c = w_cap(40, w_host_obj(W_O_CLOCK, 0), f, 2);
    memcpy(s.addr + 104, &c, 16);
    f[0] = (w_fnptr)w_rt_env;
    c = w_cap(32, w_host_obj(W_O_PROCESS, 0), f, 1);
    memcpy(s.addr + 120, &c, 16);
    return s;
}

/* ---- startup ---- */
static void w_init(void) {
    w_u32 one = 1;
    char here;
    size_t budget = (size_t)6 * 1024 * 1024;
    if (*(unsigned char *)&one != 1) {
        fputs("w: the W c target needs a little-endian machine\n", stderr);
        abort();
    }
#ifndef W_NO_POSIX
    {
        struct rlimit rl;
        rlim_t want = (rlim_t)72 * 1024 * 1024;
        if (getrlimit(RLIMIT_STACK, &rl) == 0) {
            if (rl.rlim_cur != RLIM_INFINITY && rl.rlim_cur < want &&
                (rl.rlim_max == RLIM_INFINITY || rl.rlim_max >= want)) {
                rl.rlim_cur = want;
                setrlimit(RLIMIT_STACK, &rl);
                getrlimit(RLIMIT_STACK, &rl);
            }
            if (rl.rlim_cur == RLIM_INFINITY || rl.rlim_cur >= want) budget = (size_t)64 * 1024 * 1024;
            else if (rl.rlim_cur > (rlim_t)2 * 1024 * 1024) budget = (size_t)rl.rlim_cur - (size_t)2 * 1024 * 1024;
        }
    }
#endif
    w_stack_lim = (size_t)&here - budget;
    w_frame_init();
    w_init_consts();
}

#if W_TEST
static int w_tpassed, w_tfailed;
static unsigned w_ti;
static unsigned long w_tseq0;
static int w_run_tests(void) {
    w_ref sys = w_make_system(1, 0, 0);
    for (w_ti = 0; w_ti < w_ntests; w_ti++) {
        int ok = 1;
        fwrite(w_tx + w_test_names[w_ti][0], 1, w_test_names[w_ti][1], stdout);
        fputs(" ... ", stdout);
        w_capt.n = 0;
        w_tout.n = 0;
        w_tseq0 = w_seq;
        w_in_test = 1;
        w_cs = 0;
        w_us = 0;
        if (setjmp(w_test_jb) == 0) {
            /* through a volatile pointer: the tests must not be inlined
               into this function (their locals would be live across setjmp) */
            void (*volatile w_tc)(int, w_ref) = w_test_call;
            w_tc((int)w_ti, sys);
        } else {
            ok = 0;
            w_frame_reset();
        }
        w_in_test = 0;
        if (ok) {
            w_blk *b;
            size_t nl = 0;
            for (b = w_live_first; b; b = b->next) if (b->seq >= w_tseq0) nl++;
            if (nl > 0) {
                ok = 0;
                w_puts(&w_tout, "leak: ");
                w_put_u(&w_tout, W_SZ(nl));
                w_puts(&w_tout, nl == 1 ? " allocation was not freed\n" : " allocations were not freed\n");
                b = w_live_first;
                while (b) {
                    w_blk *next = b->next;
                    if (b->seq >= w_tseq0) {
                        w_puts(&w_tout, "  ");
                        w_put_u(&w_tout, W_SZ(b->req));
                        w_puts(&w_tout, " bytes allocated at ");
                        if (b->site != 0 && w_sites[b->site].locn > 0) {
                            w_site_loc(&w_tout, b->site);
                            w_puts(&w_tout, " in ");
                            w_put_tx(&w_tout, w_sites[b->site].fn, w_sites[b->site].fnn);
                        } else {
                            w_puts(&w_tout, "?");
                        }
                        w_putc(&w_tout, '\n');
                        w_heap_free(b);
                    }
                    b = next;
                }
            }
        }
        if (ok) { w_tpassed++; fputs("ok\n", stdout); }
        else { w_tfailed++; fputs("FAIL\n", stdout); }
        if (w_tout.n) fwrite(w_tout.p, 1, w_tout.n, stdout);
        if (!ok && w_capt.n > 0) {
            fputs("--- output\n", stdout);
            fwrite(w_capt.p, 1, w_capt.n, stdout);
            if (w_capt.p[w_capt.n - 1] != '\n') fputc('\n', stdout);
            fputs("---\n", stdout);
        }
    }
    printf("%d passed, %d failed\n", w_tpassed, w_tfailed);
    w_flush_all();
#if W_INSTR
    w_instr_out();
#endif
    return w_tfailed > 0 ? 1 : 0;
}
#endif

#if W_LIB
/* --lib: the program's functions are external; a C host calls w_lib_init
   once and passes w_lib_system() as the System of W functions. */
void w_lib_init(void);
w_ref w_lib_system(int argc, char **argv);
void w_lib_flush(void);
void w_lib_init(void) { w_init(); }
w_ref w_lib_system(int argc, char **argv) { return w_make_system(0, argc, argv); }
void w_lib_flush(void) { w_flush_all(); }
#else
int main(int argc, char **argv) {
    w_init();
#if W_TEST
    (void)argc;
    (void)argv;
    return w_run_tests();
#else
    {
        w_ref sys = w_make_system(0, argc, argv);
        w_i64 st = W_MAIN_FN(sys);
        if (W_LT_S(st, W_IS(0)) || W_GT_S(st, W_IS(255))) {
            w_rep_kinds("exit code");
            w_puts(&w_rep, "main returned ");
            w_put_i(&w_rep, st);
            w_puts(&w_rep, ", outside 0...255");
            w_rep_end(W_MAIN_SITE, 0);
        }
        w_flush_all();
#if W_INSTR
        w_instr_out();
#endif
        return (int)W_LO(st);
    }
#endif
}
#endif
/* ---- end of the runtime ---- */
