/* ---- W C target, part 2: the platform shim (std/rt/c/body.c) ----------
 *
 * The runtime is W code (std/rt), compiled with the program; this part is
 * what it cannot be: the 64-bit emulation, a few float helpers of the
 * generated code, and the platform layer of std/rt/os.w (#foreign
 * w_os_*): memory, the standard streams and files (C stdio; fstat,
 * fchmod, stat, mkdir and opendir unless W_NO_POSIX), clocks, sleep,
 * random bytes (/dev/urandom), processes (fork, execve, pipe, waitpid
 * unless W_NO_POSIX), the environment, exit,
 * the call sites the generated code records (w_cs, w_us), the stack
 * budget, setjmp/longjmp around each test, and main.  Failures are
 * negative Linux errno values (w_os_errno).  The generated program
 * defines before this part: w_sdu (static data), w_init_consts,
 * w_test_call and the runtime's entry points wr_*.
 */
#define W_SD (w_sdu.b)

w_rawptr w_tp;
w_u32 w_cs;
w_u32 w_us;
size_t w_stack_lim;
static size_t w_stack_lim0;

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

/* ---- helpers of the generated code ---- */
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

/* blob relocations (ir.md §3) */
void w_rel_str(void *p, w_u32 at, w_u32 off, w_u32 len) {
    w_slice s;
    memset(&s, 0, sizeof s);
    if (len != 0) {
        s.addr = (w_rawptr)W_SD + 96 + off;
        s.hoff = 16 + off;
        s.len = W_IU(len);
    }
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

/* ---- memory: 16-aligned and zeroed, the malloc'd pointer before it ---- */
void *w_os_map(long n);
void w_os_unmap(void *p);
void *w_os_map(long n) {
    unsigned char *r = (unsigned char *)calloc(1, (size_t)n + 32), *m;
    if (!r) return 0;
    m = r + 16 + ((16 - ((size_t)r & 15)) & 15);
    memcpy(m - sizeof r, &r, sizeof r);
    return m;
}
void w_os_unmap(void *p) {
    unsigned char *r;
    memcpy(&r, (unsigned char *)p - sizeof r, sizeof r);
    free(r);
}

/* ---- errors ---- */
static long w_os_errno(int e) {
#ifdef ENOENT
    if (e == ENOENT) return -2;
#endif
#ifdef EACCES
    if (e == EACCES) return -13;
#endif
#ifdef EPERM
    if (e == EPERM) return -1;
#endif
#ifdef EISDIR
    if (e == EISDIR) return -21;
#endif
#ifdef ENOTDIR
    if (e == ENOTDIR) return -20;
#endif
#ifdef EEXIST
    if (e == EEXIST) return -17;
#endif
#ifdef EINVAL
    if (e == EINVAL) return -22;
#endif
#ifdef ENOMEM
    if (e == ENOMEM) return -12;
#endif
#ifdef ECHILD
    if (e == ECHILD) return -10;
#endif
#ifdef ENOSYS
    if (e == ENOSYS) return -38;
#endif
    /* write errors (entry.main.exit_flush reports them by name) */
#ifdef ENOSPC
    if (e == ENOSPC) return -28;
#endif
#ifdef EPIPE
    if (e == EPIPE) return -32;
#endif
#ifdef EFBIG
    if (e == EFBIG) return -27;
#endif
#ifdef EDQUOT
    if (e == EDQUOT) return -122;
#endif
#ifdef EBADF
    if (e == EBADF) return -9;
#endif
    return -5;
}

/* ---- files: 0, 1, 2 the standard streams, then w_files[fd - 3] ---- */
static FILE **w_files;
static size_t w_nfiles;
static long w_read_err;
static FILE *w_file(long fd) {
    if (fd == 0) return stdin;
    if (fd == 1) return stdout;
    if (fd == 2) return stderr;
    if (fd < 3 || (size_t)(fd - 3) >= w_nfiles) return 0;
    return w_files[fd - 3];
}
/* a new descriptor for f, or -errno (f is then closed) */
static long w_file_add(FILE *f) {
    size_t i;
    for (i = 0; i < w_nfiles; i++) if (!w_files[i]) break;
    if (i == w_nfiles) {
        FILE **nf = (FILE **)realloc(w_files, (w_nfiles + 1) * sizeof(FILE *));
        if (!nf) { fclose(f); return -12; }
        w_files = nf;
        w_nfiles++;
    }
    w_files[i] = f;
    return (long)i + 3;
}
long w_os_write(long fd, void *p, long n);
long w_os_read(long fd, void *p, long n);
long w_os_error(void);
long w_os_open(void *path, long mode);
long w_os_close(long fd);
long w_os_size(long fd, void *out);
long w_os_remove(void *path);
long w_os_write(long fd, void *p, long n) {
    FILE *f = w_file(fd);
    if (!f) return -9;
    errno = 0;
    if (n > 0 && fwrite(p, 1, (size_t)n, f) != (size_t)n) return w_os_errno(errno);
    /* the runtime buffers stdout itself; the standard streams are flushed
       at once (trap.path.flush: a report follows the program's output) */
    if (fd <= 2 && fflush(f) != 0) return w_os_errno(errno);
    return 0;
}
long w_os_read(long fd, void *p, long n) {
    FILE *f = w_file(fd);
    size_t got;
    w_read_err = 0;
    if (!f) { w_read_err = 9; return 0; }
    errno = 0;
    got = fread(p, 1, (size_t)n, f);
    if (got < (size_t)n && ferror(f)) { w_read_err = -w_os_errno(errno); clearerr(f); }
    return (long)got;
}
long w_os_error(void) { return w_read_err; }
long w_os_open(void *path, long mode) {
    const char *p = (const char *)path;
    FILE *f;
    size_t i;
    errno = 0;
    f = fopen(p, mode == 0 ? "rb" : mode == 2 ? "ab" : "wb");
    if (!f) return w_os_errno(errno);
#ifndef W_NO_POSIX
    {
        struct stat st;
        if (fstat(fileno(f), &st) == 0 && S_ISDIR(st.st_mode)) {
            fclose(f);
            return -21;
        }
        /* core.fs.executable: executable by everyone who may read it */
        if (mode == 3 && fstat(fileno(f), &st) == 0)
            (void)fchmod(fileno(f), st.st_mode | (st.st_mode & 0444) >> 2);
        /* not inherited by child processes (w_os_fork) */
        (void)fcntl(fileno(f), F_SETFD, FD_CLOEXEC);
    }
#else
    if (mode == 0) {
        /* C89 library only: a directory opens for reading but cannot be read */
        int c;
        errno = 0;
        c = getc(f);
        if (c == EOF && ferror(f)) {
            int e = errno;
            fclose(f);
            return e ? w_os_errno(e) : -21;
        }
        if (c != EOF) ungetc(c, f); else clearerr(f);
    }
#endif
    return w_file_add(f);
}
long w_os_close(long fd) {
    FILE *f = w_file(fd);
    if (!f || fd < 3) return -9;
    w_files[fd - 3] = 0;
    return fclose(f) == 0 ? 0 : -5;
}
long w_os_size(long fd, void *out) {
    FILE *f = w_file(fd);
    long pos, end;
    w_i64 n;
    if (!f) return -9;
    fflush(f);
#ifndef W_NO_POSIX
    {
        struct stat st;
        if (fstat(fileno(f), &st) == 0) {
            n = W_PDS((ptrdiff_t)st.st_size);
            memcpy(out, &n, 8);
            return 0;
        }
    }
#endif
    pos = ftell(f);
    if (pos < 0 || fseek(f, 0, SEEK_END) != 0) return -5;
    end = ftell(f);
    fseek(f, pos, SEEK_SET);
    n = W_PDS((ptrdiff_t)end);
    memcpy(out, &n, 8);
    return 0;
}
long w_os_remove(void *path) {
    errno = 0;
    return remove((const char *)path) == 0 ? 0 : w_os_errno(errno);
}

/* ---- stat (three w_u64: kind 0 file, 1 directory, 2 other; size;
   mtime in nanoseconds), mkdir, rename ---- */
long w_os_stat(void *path, void *out);
long w_os_mkdir(void *path);
long w_os_rename(void *from, void *to);
long w_os_stat(void *path, void *out) {
    w_i64 v[3];
#ifndef W_NO_POSIX
    struct stat st;
    errno = 0;
    if (stat((const char *)path, &st) != 0) return w_os_errno(errno);
    v[0] = W_IS(S_ISREG(st.st_mode) ? 0 : S_ISDIR(st.st_mode) ? 1 : 2);
    v[1] = W_PDS((ptrdiff_t)st.st_size);
    v[2] = W_MULW_S(W_PDS((ptrdiff_t)st.st_mtime), W_IS(1000000000));
#else
    /* C89 library only: a file that opens (a directory cannot be read) */
    FILE *f;
    long n = 0;
    int c;
    errno = 0;
    f = fopen((const char *)path, "rb");
    if (!f) return errno ? w_os_errno(errno) : -2;
    errno = 0;
    c = getc(f);
    v[0] = W_IS(c == EOF && ferror(f) ? 1 : 0);
    if (c != EOF && fseek(f, 0, SEEK_END) == 0) n = ftell(f);
    fclose(f);
    v[1] = W_PDS((ptrdiff_t)(n < 0 ? 0 : n));
    v[2] = W_IS(0);
#endif
    memcpy(out, v, 24);
    return 0;
}
long w_os_mkdir(void *path) {
#ifndef W_NO_POSIX
    errno = 0;
    return mkdir((const char *)path, 0777) == 0 ? 0 : w_os_errno(errno);
#else
    (void)path;
    return -38;
#endif
}
long w_os_rename(void *from, void *to) {
    errno = 0;
    return rename((const char *)from, (const char *)to) == 0 ? 0 : w_os_errno(errno);
}

/* ---- directories: one listing at a time ---- */
long w_os_dir_open(void *path);
long w_os_dir_next(void *p, long cap);
void w_os_dir_close(void);
#ifndef W_NO_POSIX
static DIR *w_dir;
long w_os_dir_open(void *path) {
    errno = 0;
    w_dir = opendir((const char *)path);
    if (!w_dir) return errno ? w_os_errno(errno) : -2;
    return 0;
}
long w_os_dir_next(void *p, long cap) {
    struct dirent *e = readdir(w_dir);
    size_t n;
    if (!e) return 0;
    n = strlen(e->d_name);
    if ((long)n > cap) n = (size_t)cap;
    memcpy(p, e->d_name, n);
    return (long)n;
}
void w_os_dir_close(void) { closedir(w_dir); }
#else
/* C89 library only: ls(1) through system() into a temporary file */
static FILE *w_dir;
static char w_dir_tmp[L_tmpnam + 1];
long w_os_dir_open(void *path) {
    const char *p = (const char *)path, *q;
    char *cmd;
    int rc;
    FILE *f;
    for (q = p; *q; q++) if (*q == '\'') return -22;
    if (!tmpnam(w_dir_tmp)) return -5;
    cmd = (char *)malloc(strlen(p) + strlen(w_dir_tmp) + 64);
    if (!cmd) return -12;
    sprintf(cmd, "ls -1a '%s/.' > '%s' 2>/dev/null", p, w_dir_tmp);
    rc = system(cmd);
    free(cmd);
    if (rc != 0) {
        remove(w_dir_tmp);
        /* core.fs.errors: an existing file is not a directory */
        errno = 0;
        f = fopen(p, "rb");
        if (f) { fclose(f); return -20; }
        return errno ? w_os_errno(errno) : -2;
    }
    w_dir = fopen(w_dir_tmp, "r");
    if (!w_dir) { remove(w_dir_tmp); return -5; }
    return 0;
}
long w_os_dir_next(void *p, long cap) {
    char line[4096];
    size_t l;
    if (!fgets(line, sizeof line, w_dir)) return 0;
    l = strlen(line);
    while (l && (line[l - 1] == '\n' || line[l - 1] == '\r')) line[--l] = 0;
    if (l == 0) return w_os_dir_next(p, cap);
    if ((long)l > cap) l = (size_t)cap;
    memcpy(p, line, l);
    return (long)l;
}
void w_os_dir_close(void) { fclose(w_dir); remove(w_dir_tmp); }
#endif

/* ---- clocks (0 the wall clock, 1 the monotonic clock: nanoseconds), environment, exit ---- */
void w_os_clock(long id, void *out);
void *w_os_getenv(void *name);
void w_os_exit(long code);
void w_os_abort(void);
void w_os_clock(long id, void *out) {
    w_i64 t;
#ifndef W_NO_POSIX
    struct timespec ts;
    clock_gettime(id == 1 ? CLOCK_MONOTONIC : CLOCK_REALTIME, &ts);
    t = W_ADDW_S(W_MULW_S(W_PDS((ptrdiff_t)ts.tv_sec), W_IS(1000000000)), W_PDS((ptrdiff_t)ts.tv_nsec));
#else
    if (id == 1) t = W_F2S((double)clock() * (1e9 / CLOCKS_PER_SEC));
    else t = W_MULW_S(W_F2S((double)time(0)), W_IS(1000000000));
#endif
    memcpy(out, &t, 8);
}
void *w_os_getenv(void *name) { return getenv((const char *)name); }

/* ---- sleep, random bytes ---- */
void w_os_sleep(long sec, long nsec);
long w_os_random(void *p, long n);
void w_os_sleep(long sec, long nsec) {
#ifndef W_NO_POSIX
    struct timespec ts, rem;
    ts.tv_sec = (time_t)sec;
    ts.tv_nsec = nsec;
    while (nanosleep(&ts, &rem) != 0 && errno == EINTR) ts = rem;
#else
    /* C89 library only: busy-wait on clock(), which is also the monotonic
     * clock here (w_os_clock), so the sleep is never shorter than asked.
     * time(0) counts whole seconds: waiting for it to pass an end second
     * could return at once. */
    double ticks = ((double)sec + (double)nsec / 1e9) * (double)CLOCKS_PER_SEC;
    clock_t start = clock();
    while ((double)(clock() - start) < ticks) { }
#endif
}
long w_os_random(void *p, long n) {
    FILE *f = fopen("/dev/urandom", "rb");
    size_t got;
    if (!f) return -5;
    got = fread(p, 1, (size_t)n, f);
    fclose(f);
    return got == (size_t)n ? 0 : -5;
}

/* ---- processes: raw descriptors (std/rt/os.w spawn_raw) ---- */
long w_os_pipe(void *out);
long w_os_adopt(long fd, w_bool write);
void w_os_rclose(long fd);
long w_os_rread(long fd, void *p, long n);
void w_os_rwrite(long fd, void *p, long n);
long w_os_ropen(void *path, w_bool write);
long w_os_fork(void);
long w_os_dup2(long fd, long to);
long w_os_chdir(void *path);
long w_os_execve(void *path, void *argv, void *envp);
void w_os_exit_now(long code);
long w_os_waitpid(long pid, void *out);
#ifndef W_NO_POSIX
extern char **environ;
long w_os_pipe(void *out) {
    int fd[2];
    w_i64 v[2];
    if (pipe(fd) != 0) return w_os_errno(errno);
    (void)fcntl(fd[0], F_SETFD, FD_CLOEXEC);
    (void)fcntl(fd[1], F_SETFD, FD_CLOEXEC);
    v[0] = W_IS(fd[0]);
    v[1] = W_IS(fd[1]);
    memcpy(out, v, 16);
    return 0;
}
long w_os_adopt(long fd, w_bool write) {
    FILE *f = fdopen((int)fd, write ? "wb" : "rb");
    if (!f) { long e = w_os_errno(errno); close((int)fd); return e; }
    return w_file_add(f);
}
void w_os_rclose(long fd) { close((int)fd); }
long w_os_rread(long fd, void *p, long n) {
    long r;
    do r = (long)read((int)fd, p, (size_t)n); while (r < 0 && errno == EINTR);
    return r < 0 ? w_os_errno(errno) : r;
}
void w_os_rwrite(long fd, void *p, long n) { (void)!write((int)fd, p, (size_t)n); }
long w_os_ropen(void *path, w_bool write) {
    int fd = open((const char *)path, write ? O_WRONLY : O_RDONLY);
    return fd < 0 ? w_os_errno(errno) : (long)fd;
}
long w_os_fork(void) {
    pid_t pid;
    fflush(0);
    pid = fork();
    return pid < 0 ? w_os_errno(errno) : (long)pid;
}
long w_os_dup2(long fd, long to) { return dup2((int)fd, (int)to) < 0 ? w_os_errno(errno) : 0; }
long w_os_chdir(void *path) { return chdir((const char *)path) != 0 ? w_os_errno(errno) : 0; }
/* argv, envp: 0-terminated arrays of w_u64 addresses (envp 0: environ) */
static char **w_cvec(void *a) {
    size_t n = 0, i;
    char **v;
    w_u64 x;
    for (;; n++) { memcpy(&x, (char *)a + 8 * n, 8); if (W_U2P(x) == 0) break; }
    v = (char **)malloc((n + 1) * sizeof *v);
    if (!v) return 0;
    for (i = 0; i <= n; i++) { memcpy(&x, (char *)a + 8 * i, 8); v[i] = (char *)W_U2P(x); }
    return v;
}
long w_os_execve(void *path, void *argv, void *envp) {
    char **av = w_cvec(argv), **ev = envp ? w_cvec(envp) : environ;
    if (!av || !ev) return -12;
    execve((const char *)path, av, ev);
    return w_os_errno(errno);
}
void w_os_exit_now(long code) { _exit((int)code); }
long w_os_waitpid(long pid, void *out) {
    int st = 0;
    w_u32 v;
    pid_t r;
    do r = waitpid((pid_t)pid, &st, 0); while (r < 0 && errno == EINTR);
    if (r < 0) return w_os_errno(errno);
    /* the status as Linux encodes it */
    v = WIFEXITED(st) ? (w_u32)(WEXITSTATUS(st) & 0xFF) << 8 : WIFSIGNALED(st) ? (w_u32)(WTERMSIG(st) & 0x7F) : 0;
    memcpy(out, &v, 4);
    return 0;
}
#else
/* C89 library only: no processes */
long w_os_pipe(void *out) { (void)out; return -38; }
long w_os_adopt(long fd, w_bool write) { (void)fd; (void)write; return -38; }
void w_os_rclose(long fd) { (void)fd; }
long w_os_rread(long fd, void *p, long n) { (void)fd; (void)p; (void)n; return -38; }
void w_os_rwrite(long fd, void *p, long n) { (void)fd; (void)p; (void)n; }
long w_os_ropen(void *path, w_bool write) { (void)path; (void)write; return -38; }
long w_os_fork(void) { return -38; }
long w_os_dup2(long fd, long to) { (void)fd; (void)to; return -38; }
long w_os_chdir(void *path) { (void)path; return -38; }
long w_os_execve(void *path, void *argv, void *envp) { (void)path; (void)argv; (void)envp; return -38; }
void w_os_exit_now(long code) { exit((int)code); }
long w_os_waitpid(long pid, void *out) { (void)pid; (void)out; return -38; }
#endif
void w_os_exit(long code) {
    fflush(stdout);
    fflush(stderr);
    exit((int)code);
}
void w_os_abort(void) {
    fflush(stdout);
    fflush(stderr);
    abort();
}

/* ---- call sites, the stack budget ---- */
unsigned int w_os_cs(void);
unsigned int w_os_us(void);
void w_os_stack(w_bool reserve);
unsigned int w_os_cs(void) { return (unsigned int)w_cs; }
unsigned int w_os_us(void) { return (unsigned int)w_us; }
/* the trap path may use 1 MiB below the budget */
void w_os_stack(w_bool reserve) { w_stack_lim = reserve ? w_stack_lim0 - (size_t)1024 * 1024 : w_stack_lim0; }

/* ---- tests: a trap in test i resumes w_os_test, which returns 0 ---- */
static jmp_buf w_test_jb;
w_bool w_os_test(long i, void *sys);
void w_os_resume(void);
w_bool w_os_test(long i, void *sys) {
    w_ref s;
    memcpy(&s, sys, sizeof s);
    w_cs = 0;
    w_us = 0;
    if (setjmp(w_test_jb) == 0) {
        /* through a volatile pointer: the tests must not be inlined into
           this function (their locals would be live across setjmp) */
        void (*volatile w_tc)(int, w_ref) = w_test_call;
        w_tc((int)i, s);
        return 1;
    }
    return 0;
}
void w_os_resume(void) { longjmp(w_test_jb, 1); }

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
    w_stack_lim0 = (size_t)&here - budget;
    w_stack_lim = w_stack_lim0;
    w_init_consts();
}

int main(int argc, char **argv) {
    w_init();
    wr_start(W_IU((w_u32)argc), W_P2U((w_rawptr)argv));
    return 0;
}
/* ---- end of the shim ---- */
