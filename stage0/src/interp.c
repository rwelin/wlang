/* interp.c - the IR interpreter: memory, prepared code, execution, traps.
 *
 * Each IR function is translated once, on its first call, into prepared
 * code (XIns): register numbers become byte offsets in the frame, types
 * become small operation variants and constants are decoded.  The main
 * loop (exec) is a switch over prepared instructions with an explicit call
 * stack, so W recursion never recurses in C.  Traps longjmp to the
 * innermost interp_protect.  See interpint.h for the memory model.
 */
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <float.h>
#include "interpint.h"
#include "interp.h"
#include "fltfmt.h"
#include "instr.h"
#include "check.h"
#include "types.h"
#include "value.h"
#include "token.h"

/* ---- 64-bit words ---- */

static int host_le = -1;

static void host_check(void)
{
    union { U32 x; U8 b[sizeof(U32)]; } u;
    u.x = 1;
    host_le = u.b[0] == 1;
    if (sizeof(double) != 8 || sizeof(float) != 4 || DBL_MANT_DIG != 53 || FLT_MANT_DIG != 24)
        fatal("the interpreter needs IEEE 754 float and double");
}

#if W_NATIVE64
#define SIGN64 0x8000000000000000UL
W64 w_k(unsigned long v) { return v; }
unsigned long w_ul(W64 v) { return v; }
U32 w_lo(W64 v) { return (U32)(v & 0xFFFFFFFFUL); }
U32 w_hi(W64 v) { return (U32)(v >> 32); }
W64 w_make(U32 hi, U32 lo) { return ((W64)hi << 32) | (W64)lo; }
int w_is_neg(W64 v) { return (v & SIGN64) != 0; }
U64 w_to_u64(W64 v) { return u64_make(v >> 32, v & 0xFFFFFFFFUL); }
W64 w_from_u64(U64 v) { return (v.hi << 32) | v.lo; }
#define WADD(a, b) ((a) + (b))
#define WSUB(a, b) ((a) - (b))
#define WMUL(a, b) ((a) * (b))
#define WAND(a, b) ((a) & (b))
#define WOR(a, b) ((a) | (b))
#define WXOR(a, b) ((a) ^ (b))
#define WNOT(a) (~(a))
#define WSHL(a, n) ((a) << (n))
#define WSHR(a, n) ((a) >> (n))
#define WEQ(a, b) ((a) == (b))
#define WLTU(a, b) ((a) < (b))
#define WLTS(a, b) (((a) ^ SIGN64) < ((b) ^ SIGN64))
#define WZ(a) ((a) == 0)
#define WK(v) ((W64)(v))
static W64 wsar(W64 a, unsigned n)
{
    return (a & SIGN64) ? ~((~a) >> n) : a >> n;
}
#else
W64 w_k(unsigned long v) { return u64_from_ul(v); }
unsigned long w_ul(W64 v) { return u64_to_ul(v); }
U32 w_lo(W64 v) { return (U32)(v.lo & 0xFFFFFFFFUL); }
U32 w_hi(W64 v) { return (U32)(v.hi & 0xFFFFFFFFUL); }
W64 w_make(U32 hi, U32 lo) { return u64_make(hi, lo); }
int w_is_neg(W64 v) { return i64_is_neg(v); }
U64 w_to_u64(W64 v) { return v; }
W64 w_from_u64(U64 v) { return v; }
#define WADD(a, b) u64_add(a, b)
#define WSUB(a, b) u64_sub(a, b)
#define WMUL(a, b) u64_mul(a, b)
#define WAND(a, b) u64_and(a, b)
#define WOR(a, b) u64_or(a, b)
#define WXOR(a, b) u64_xor(a, b)
#define WNOT(a) u64_not(a)
#define WSHL(a, n) u64_shl(a, n)
#define WSHR(a, n) u64_shr(a, n)
#define WEQ(a, b) u64_eq(a, b)
#define WLTU(a, b) (u64_cmp(a, b) < 0)
#define WLTS(a, b) (i64_cmp(a, b) < 0)
#define WZ(a) u64_is_zero(a)
#define WK(v) u64_from_ul((unsigned long)(v))
static W64 wsar(W64 a, unsigned n)
{
    return i64_sar(a, n);
}
#endif

/* Integer kinds (XIns.x of integer operations): bits | KSIGNED. */
#define KSIGNED 0x80
#define KBITS(x) ((unsigned)((x) & 0x7F))

static unsigned kind_of(U32 t)
{
    U32 b = type_base(t);
    if (TKIND(b) == TY_BOOL)
        return 1;
    return (unsigned)ir_int_bits(t) | (ir_int_signed(t) ? KSIGNED : 0);
}

/* Truncates v to the kind's width and sign- or zero-extends it. */
static W64 wnorm(W64 v, unsigned x)
{
    unsigned bits = KBITS(x);
    if (bits >= 64)
        return v;
#if W_NATIVE64
    v &= ((W64)1 << bits) - 1;
    if (x & KSIGNED) {
        W64 s = (W64)1 << (bits - 1);
        v = (v ^ s) - s;
    }
    return v;
#else
    return (x & KSIGNED) ? i64_trunc(v, bits) : u64_trunc(v, bits);
#endif
}

W64 rd64(const U8 *p)
{
#if W_NATIVE64
    W64 v;
    if (host_le) {
        memcpy(&v, p, 8);
        return v;
    }
    return ((W64)p[0]) | ((W64)p[1] << 8) | ((W64)p[2] << 16) | ((W64)p[3] << 24) | ((W64)p[4] << 32) |
           ((W64)p[5] << 40) | ((W64)p[6] << 48) | ((W64)p[7] << 56);
#else
    return u64_make((unsigned long)p[4] | ((unsigned long)p[5] << 8) | ((unsigned long)p[6] << 16) |
                        ((unsigned long)p[7] << 24),
                    (unsigned long)p[0] | ((unsigned long)p[1] << 8) | ((unsigned long)p[2] << 16) |
                        ((unsigned long)p[3] << 24));
#endif
}

U32 rd32(const U8 *p)
{
    return (U32)((unsigned long)p[0] | ((unsigned long)p[1] << 8) | ((unsigned long)p[2] << 16) |
                 ((unsigned long)p[3] << 24));
}

void wr32(U8 *p, U32 v)
{
    p[0] = (U8)(v & 0xFF);
    p[1] = (U8)((v >> 8) & 0xFF);
    p[2] = (U8)((v >> 16) & 0xFF);
    p[3] = (U8)((v >> 24) & 0xFF);
}

void wr64(U8 *p, W64 v)
{
#if W_NATIVE64
    if (host_le) {
        memcpy(p, &v, 8);
        return;
    }
#endif
    wr32(p, w_lo(v));
    wr32(p + 4, w_hi(v));
}

/* n-byte little-endian integer (zero-extended) */
static W64 rdn(const U8 *p, U32 n)
{
#if W_NATIVE64
    if (host_le) {
        W64 v = 0;
        memcpy(&v, p, n);
        return v;
    }
#endif
    switch (n) {
    case 1: return WK(p[0]);
    case 2: return WK((unsigned long)p[0] | ((unsigned long)p[1] << 8));
    case 4: return WK(rd32(p));
    default: return rd64(p);
    }
}

static void wrn(U8 *p, W64 v, U32 n)
{
#if W_NATIVE64
    if (host_le) {
        memcpy(p, &v, n);
        return;
    }
#endif
    switch (n) {
    case 1: p[0] = (U8)(w_lo(v) & 0xFF); break;
    case 2: p[0] = (U8)(w_lo(v) & 0xFF); p[1] = (U8)((w_lo(v) >> 8) & 0xFF); break;
    case 4: wr32(p, w_lo(v)); break;
    default: wr64(p, v);
    }
}

static double rdf(const U8 *p, U32 bits)
{
    U8 t[8];
    U32 i, n = bits / 8;
    for (i = 0; i < n; i++)
        t[i] = host_le ? p[i] : p[n - 1 - i];
    if (bits == 32) {
        float f;
        memcpy(&f, t, 4);
        return (double)f;
    } else {
        double d;
        memcpy(&d, t, 8);
        return d;
    }
}

static void wrf(U8 *p, double d, U32 bits)
{
    U8 t[8];
    U32 i, n = bits / 8;
    if (bits == 32) {
        float f = (float)d;
        memcpy(t, &f, 4);
    } else {
        memcpy(t, &d, 8);
    }
    for (i = 0; i < n; i++)
        p[i] = host_le ? t[i] : t[n - 1 - i];
}

W64 reg_w(const U8 *p)
{
    W64 v;
    memcpy(&v, p, sizeof v);
    return v;
}

void set_reg_w(U8 *p, W64 v)
{
    memcpy(p, &v, sizeof v);
}

static double reg_f(const U8 *p)
{
    double d;
    memcpy(&d, p, sizeof d);
    return d;
}

static void set_reg_f(U8 *p, double d)
{
    memcpy(p, &d, sizeof d);
}

/* ---- overflow-checked arithmetic (1 = overflow) ---- */

static int ovf_add(unsigned x, W64 a, W64 b, W64 *r)
{
    *r = WADD(a, b);
    if (KBITS(x) < 64)
        return !WEQ(wnorm(*r, x), *r);
#if W_NATIVE64
    if (x & KSIGNED)
        return (((a ^ *r) & (b ^ *r)) & SIGN64) != 0;
    return *r < a;
#else
    return (x & KSIGNED) ? i64_add_ovf(a, b, r) : u64_add_ovf(a, b, r);
#endif
}

static int ovf_sub(unsigned x, W64 a, W64 b, W64 *r)
{
    *r = WSUB(a, b);
    if (KBITS(x) < 64)
        return !WEQ(wnorm(*r, x), *r);
#if W_NATIVE64
    if (x & KSIGNED)
        return (((a ^ b) & (a ^ *r)) & SIGN64) != 0;
    return a < b;
#else
    return (x & KSIGNED) ? i64_sub_ovf(a, b, r) : u64_sub_ovf(a, b, r);
#endif
}

static int ovf_mul(unsigned x, W64 a, W64 b, W64 *r)
{
    *r = WMUL(a, b);
    if (KBITS(x) <= 32)
        return !WEQ(wnorm(*r, x), *r);
#if W_NATIVE64
    if (x & KSIGNED) {
        int neg = ((a ^ b) & SIGN64) != 0;
        W64 ua = (a & SIGN64) ? 0 - a : a, ub = (b & SIGN64) ? 0 - b : b, p = ua * ub;
        if (ua && p / ua != ub)
            return 1;
        return neg ? p > SIGN64 : p > SIGN64 - 1;
    }
    return a && *r / a != b;
#else
    return (x & KSIGNED) ? i64_mul_ovf(a, b, r) : u64_mul_ovf(a, b, r);
#endif
}

W64 w_add(W64 a, W64 b)
{
    return WADD(a, b);
}

W64 w_sub(W64 a, W64 b)
{
    return WSUB(a, b);
}

static W64 kmin(unsigned x)
{
    return wnorm(WSHL(WK(1), KBITS(x) - 1), x);
}

/* 0 ok, 1 division by zero, 2 overflow */
static int idivmod(unsigned x, W64 a, W64 b, W64 *q, W64 *rm)
{
    if (WZ(b))
        return 1;
    if ((x & KSIGNED) && WEQ(a, kmin(x)) && WEQ(b, wnorm(WNOT(WK(0)), x)))
        return 2;
#if W_NATIVE64
    if (x & KSIGNED) {
        int na = (a & SIGN64) != 0, nb = (b & SIGN64) != 0;
        W64 ua = na ? 0 - a : a, ub = nb ? 0 - b : b, uq = ua / ub, ur = ua % ub;
        *q = (na != nb) ? 0 - uq : uq;
        *rm = na ? 0 - ur : ur;
    } else {
        *q = a / b;
        *rm = a % b;
    }
#else
    if (x & KSIGNED)
        i64_divmod(a, b, q, rm);
    else
        u64_divmod(a, b, q, rm);
#endif
    return 0;
}

/* ---- segments and memory ---- */

W64 vaddr(U32 seg, U32 off)
{
    return w_make(seg, off);
}

U32 seg_new(Interp *I, int kind, U32 size)
{
    Seg *s;
    if (I->nsegs == 0xFFFFFFF0UL)
        itrap(I, "out of memory", 0, "interpreter segment table exhausted");
    if (I->nsegs + 1 > I->capsegs)
        I->segs = (Seg *)grow_array(I->segs, &I->capsegs, I->nsegs + 1, sizeof(Seg));
    s = &I->segs[I->nsegs];
    memset(s, 0, sizeof *s);
    s->kind = (U8)kind;
    s->size = size;
    s->cap = size;
    s->mem = size ? (U8 *)calloc(size, 1) : 0;
    if (size && !s->mem)
        fatal("out of memory");
    return I->nsegs++;
}

void seg_resize(Interp *I, U32 si, U32 size)
{
    Seg *s = &I->segs[si];
    if (size > s->cap) {
        U32 nc = s->cap ? s->cap : 256;
        while (nc < size)
            nc = nc > 0x7FFFFFFFUL ? 0xFFFFFFFFUL : nc * 2;
        s->mem = (U8 *)xrealloc(s->mem, nc);
        memset(s->mem + s->cap, 0, nc - s->cap);
        s->cap = nc;
    }
    s->size = size;
}

static U8 dummy[8];

static void bad_access(Interp *I, W64 addr, U32 n)
{
    char b[24];
    u64_to_hex(w_to_u64(addr), b);
    itrap(I, "invalid access", I->cur_site, "access of %lu bytes at address 0x%s, outside any allocation (unsafe code broke an invariant)",
          (unsigned long)n, b);
}

U8 *vptr(Interp *I, W64 addr, U32 n)
{
    U32 s = w_hi(addr), o = w_lo(addr);
    Seg *sg;
    if (s >= I->nsegs)
        bad_access(I, addr, n);
    sg = &I->segs[s];
    if (o > sg->size || n > sg->size - o)
        bad_access(I, addr, n);
    if (!sg->mem)
        return dummy;
    return sg->mem + o;
}

/* vptr without trapping (0 if invalid) */
static U8 *vptr_q(Interp *I, W64 addr, U32 n)
{
    U32 s = w_hi(addr), o = w_lo(addr);
    Seg *sg;
    if (s >= I->nsegs)
        return 0;
    sg = &I->segs[s];
    if (o > sg->size || n > sg->size - o || !sg->mem)
        return 0;
    return sg->mem + o;
}

void make_ref(U8 *dst, W64 addr, U32 gen, U32 hoff)
{
    wr64(dst, addr);
    wr32(dst + 8, gen);
    wr32(dst + 12, hoff);
}

static void stale(Interp *I, const U8 *hp, U32 gen, U32 site)
{
    U32 found = rd32(hp), flags = rd32(hp + 4);
    const char *what = (flags & HF_FRAME) ? "frame" : (flags & HF_STATIC) ? "static" : "heap";
    if (flags & HF_POISON)
        itrap(I, "poison", site, "access through a poison reference");
    itrap(I, "stale", site, "reference expects generation %lu, %s header has generation %lu%s", (unsigned long)gen,
          what, (unsigned long)found,
          (flags & HF_FRAME) ? " (the local's frame has ended)" : found == GEN_RETIRED ? " (retired)" : "");
}

static void chkgen(Interp *I, const U8 *ref, U32 site)
{
    W64 addr = rd64(ref);
    U32 gen = rd32(ref + 8), hoff = rd32(ref + 12);
    U8 *hp = vptr_q(I, WSUB(addr, WK(hoff)), 16);
    if (!hp) {
        I->cur_site = site;
        bad_access(I, addr, 16);
    }
    if (rd32(hp) != gen)
        stale(I, hp, gen, site);
}

U8 *ref_mem(Interp *I, const U8 *ref, U32 n, U32 site)
{
    chkgen(I, ref, site);
    I->cur_site = site;
    return vptr(I, rd64(ref), n);
}

/* ---- the static segment ---- */

static void static_sync(Interp *I)
{
    Seg *s = &I->segs[SEG_STATIC];
    U32 need = ST_DATA + irm.ndata;
    if (I->static_synced == irm.ndata)
        return;
    seg_resize(I, SEG_STATIC, need);
    s = &I->segs[SEG_STATIC];
    memcpy(s->mem + ST_DATA + I->static_synced, irm.data + I->static_synced, irm.ndata - I->static_synced);
    I->static_synced = irm.ndata;
    wr32(s->mem + ST_HDR, 0);
    wr32(s->mem + ST_HDR + 4, HF_STATIC);
    wr64(s->mem + ST_HDR + 8, WK(irm.ndata));
}

static void static_str_ref(U8 *dst, U32 off, U32 len)
{
    make_ref(dst, vaddr(SEG_STATIC, ST_DATA + off), 0, ST_DATA - ST_HDR + off);
    wr64(dst + 16, WK(len));
}

static void poison_ref(U8 *dst)
{
    make_ref(dst, vaddr(SEG_STATIC, ST_POISON_HDR + 16), GEN_RETIRED, 16);
}

/* ---- host segment ---- */

U32 host_alloc(Interp *I, U32 n)
{
    U32 off = (I->host_next + 7) & ~(U32)7;
    if (off + n < off)
        fatal("host segment exhausted");
    seg_resize(I, SEG_HOST, off + n);
    I->host_next = off + n;
    memset(I->segs[SEG_HOST].mem + off, 0, n);
    return off;
}

void host_ref(U8 *dst, U32 off)
{
    make_ref(dst, vaddr(SEG_HOST, off), 0, off);
}

/* ---- heap ---- */

int heap_alloc(Interp *I, U32 owner, W64 size, W64 align, U8 *block)
{
    U32 s, start, sz, al;
    if (w_is_neg(size) || w_hi(size) != 0 || w_is_neg(align) || w_hi(align) != 0)
        return 0;
    sz = w_lo(size);
    al = w_lo(align);
    if (al == 0 || (al & (al - 1)) || al > 4096)
        itrap(I, "requires", I->cur_site, "allocator: align %lu is not a power of two <= 4096", (unsigned long)al);
    start = al > 16 ? al : 16;
    if (sz > 0xFFFFFFFFUL - 17 - start)
        return 0;
    s = seg_new(I, SGK_HEAP, start + sz);
    I->segs[s].owner = owner;
    I->segs[s].start = start;
    I->segs[s].site = user_site(I, I->cur_site);
    wr32(I->segs[s].mem, 1);
    wr32(I->segs[s].mem + 4, 0);
    wr64(I->segs[s].mem + 8, WK(start - 16 + sz));
    wr64(block, vaddr(s, start));
    wr64(block + 8, vaddr(s, 0));
    wr64(block + 16, WK(sz));
    return 1;
}

void heap_free(Interp *I, U32 owner, const U8 *block)
{
    W64 addr = rd64(block), hdr = rd64(block + 8);
    U32 s = w_hi(hdr), gen;
    Seg *sg;
    (void)owner;
    if (s >= I->nsegs || w_lo(hdr) != 0 || I->segs[s].kind != SGK_HEAP) {
        U8 *hp = vptr_q(I, hdr, 16);
        if (hp && (rd32(hp + 4) & HF_FRAME))
            itrap(I, "bad free", I->cur_site, "free of a reference to a local (frame header)");
        if (hp && (rd32(hp + 4) & HF_STATIC))
            itrap(I, "bad free", I->cur_site, "free of static data");
        itrap(I, "bad free", I->cur_site, "free of a block this allocator did not allocate");
    }
    sg = &I->segs[s];
    if (sg->freed)
        itrap(I, "bad free", I->cur_site, "double free (header generation %lu is no longer live)",
              (unsigned long)rd32(sg->mem));
    if (w_hi(addr) != s || w_lo(addr) != sg->start)
        itrap(I, "bad free", I->cur_site, "free of a reference that is not the start of its allocation");
    gen = rd32(sg->mem);
    wr32(sg->mem, gen == GEN_RETIRED - 1 ? GEN_RETIRED : gen + 1);
    sg->freed = 1;
    sg->mem = (U8 *)xrealloc(sg->mem, 16);
    sg->size = sg->cap = 16;
}

/* ---- sites and traps ---- */

void format_site(Buf *b, U32 site)
{
    IrSite *s = &irm.sites[site];
    File *f;
    U32 line, col;
    if (!site) {
        buf_puts(b, "<unknown>");
        return;
    }
    f = prog.files[s->file];
    file_linecol(f, s->off, &line, &col);
    if (prog.mods[prog.file_module[s->file]].is_std) {
        /* std files print as std/<module>/<file>: independent of the install */
        const char *base = strrchr(f->path, '/');
        buf_puts(b, prog.mods[prog.file_module[s->file]].path);
        buf_putc(b, '/');
        buf_puts(b, base ? base + 1 : f->path);
    } else {
        buf_puts(b, FILE_DPATH(f));
    }
    buf_putc(b, ':');
    buf_putul(b, (unsigned long)line);
    buf_putc(b, ':');
    buf_putul(b, (unsigned long)col);
}

static void put_fname(Buf *b, U32 irf)
{
    buf_putn(b, (const char *)irm.data + irm.funcs[irf].name, irm.funcs[irf].name_len);
}

/* test.output.format: leak sites are the innermost call outside std */
static int irf_is_user(U32 irf)
{
    U32 fu = irm.funcs[irf].func;
    return fu && !prog.mods[prog.funcs[fu].module].is_std && !(irm.funcs[irf].flags & IRF_THUNK);
}

U32 user_site(Interp *I, U32 cur)
{
    U32 i;
    if (!I->nframes)
        return cur;
    if (irf_is_user(I->frames[I->nframes - 1].f->irf))
        return cur;
    for (i = I->nframes - 1; i > 0; i--)
        if (irf_is_user(I->frames[i - 1].f->irf))
            return I->frames[i].call_site;
    return cur;
}

void itrap(Interp *I, const char *kind, U32 site, const char *fmt, ...)
{
    va_list ap;
    Buf *b = &I->report;
    IrSite *s = &irm.sites[site];
    I->trap_kind = kind;
    I->trap_site = site;
    if (!I->ct)
        instr_trap_close();     /* instr.zone.trap */
    I->trap_call_site = I->nframes ? I->frames[I->nframes - 1].call_site : 0;
    va_start(ap, fmt);
    vsprintf(I->trap_msg, fmt, ap);
    va_end(ap);
    b->n = 0;
    buf_puts(b, "trap: ");
    buf_puts(b, kind);
    buf_puts(b, ": ");
    buf_puts(b, I->trap_msg);
    buf_putc(b, '\n');
    if (site) {
        buf_puts(b, "  at ");
        format_site(b, site);
        buf_puts(b, " in ");
        put_fname(b, s->func);
        buf_putc(b, '\n');
        if (s->cond_len && (s->kind == SITE_ASSERT || s->kind == SITE_AUDIT || s->kind == SITE_REQUIRES ||
                            s->kind == SITE_ENSURES)) {
            buf_puts(b, "  condition: ");
            buf_putn(b, (const char *)irm.data + s->cond, s->cond_len);
            buf_putc(b, '\n');
        }
        if (s->kind == SITE_REQUIRES && I->trap_call_site) {
            buf_puts(b, "  called from ");
            format_site(b, I->trap_call_site);
            buf_putc(b, '\n');
        }
    }
    if (I->ct && I->nframes) {
        /* compile-time call stack, innermost first (thunks are not shown) */
        U32 k, shown = 0;
        for (k = I->nframes; k > 0; k--) {
            Frame *fr = &I->frames[k - 1];
            if (irm.funcs[fr->f->irf].flags & IRF_THUNK)
                continue;
            if (!shown++)
                buf_puts(b, "  compile-time call stack:\n");
            buf_puts(b, "    ");
            put_fname(b, fr->f->irf);
            if (fr->call_site) {
                buf_puts(b, " called at ");
                format_site(b, fr->call_site);
            }
            buf_putc(b, '\n');
            if (shown >= 20 && k > 2) {
                buf_puts(b, "    ...\n");
                break;
            }
        }
    }
    if (!I->jb)
        fatal("trap outside the interpreter");
    longjmp(*I->jb, 1);
}

static const char *site_kind_name(int k)
{
    switch (k) {
    case SITE_ASSERT: case SITE_AUDIT: return "assert";
    case SITE_REQUIRES: return "requires";
    case SITE_ENSURES: return "ensures";
    case SITE_PANIC: return "panic";
    case SITE_BOUNDS: return "bounds";
    case SITE_STRB: return "string boundary";
    case SITE_STALE: return "stale";
    case SITE_PLACEHOLDER: return "placeholder";
    case SITE_OVERFLOW: return "overflow";
    case SITE_DIVISION: return "division";
    case SITE_SHIFT: return "shift";
    case SITE_CAST: return "cast";
    case SITE_UNWRAP: return "unwrap";
    case SITE_ANYTYPE: return "any type";
    case SITE_EXIT: return "exit code";
    default: return "internal";
    }
}

static void w_dec(Buf *b, W64 v, int sgn)
{
    char t[24];
    if (sgn)
        i64_to_dec(w_to_u64(v), t);
    else
        u64_to_dec(w_to_u64(v), t);
    buf_puts(b, t);
}

static const char *dec(W64 v, int sgn, char *t)
{
    if (sgn)
        i64_to_dec(w_to_u64(v), t);
    else
        u64_to_dec(w_to_u64(v), t);
    return t;
}

static const char *op_text(U32 op)
{
    switch (op) {
    case T_PLUS: return "+";
    case T_MINUS: return "-";
    case T_STAR: return "*";
    case T_SLASH: return "/";
    case T_PERCENT: return "%";
    case T_SHL: return "<<";
    case T_SHR: return ">>";
    case T_PLUS_ASSIGN: return "+=";
    case T_MINUS_ASSIGN: return "-=";
    case T_STAR_ASSIGN: return "*=";
    case T_SLASH_ASSIGN: return "/=";
    case T_PERCENT_ASSIGN: return "%=";
    case T_SHL_ASSIGN: return "<<=";
    case T_SHR_ASSIGN: return ">>=";
    default: return "?";
    }
}

static const char *kname(unsigned x)
{
    static const char *const sn[] = { "i8", "i16", "i32", "i64" };
    static const char *const un[] = { "u8", "u16", "u32", "u64" };
    unsigned b = KBITS(x), i = b == 8 ? 0 : b == 16 ? 1 : b == 32 ? 2 : 3;
    if (b == 1)
        return "bool";
    return (x & KSIGNED) ? sn[i] : un[i];
}

/* ---- value formatting (panic / assert messages) ---- */

static void put_utf8(Buf *b, U32 r)
{
    if (r < 0x80) {
        buf_putc(b, (int)r);
    } else if (r < 0x800) {
        buf_putc(b, (int)(0xC0 | (r >> 6)));
        buf_putc(b, (int)(0x80 | (r & 0x3F)));
    } else if (r < 0x10000) {
        buf_putc(b, (int)(0xE0 | (r >> 12)));
        buf_putc(b, (int)(0x80 | ((r >> 6) & 0x3F)));
        buf_putc(b, (int)(0x80 | (r & 0x3F)));
    } else {
        buf_putc(b, (int)(0xF0 | (r >> 18)));
        buf_putc(b, (int)(0x80 | ((r >> 12) & 0x3F)));
        buf_putc(b, (int)(0x80 | ((r >> 6) & 0x3F)));
        buf_putc(b, (int)(0x80 | (r & 0x3F)));
    }
}

/* Shortest decimal form of d that reads back as d (bits: 32 or 64), in
 * the format of fmt.write_float: integral values get ".0"; exponents are
 * written as e+NN / e-NN; nan, inf, -inf. */
/* trap.format.float (exact; fltfmt.c) */
static U32 fmt_float(char *out, double d, int bits)
{
    return (U32)flt_format(out, d, bits == 32 ? 32 : 64);
}

static void fmt_value(Buf *b, U32 t, const U8 *p)
{
    U32 bt = type_base(t);
    switch (TKIND(bt)) {
    case TY_INT:
        w_dec(b, reg_w(p), ir_int_signed(t));
        return;
    case TY_BOOL:
        buf_puts(b, WZ(reg_w(p)) ? "false" : "true");
        return;
    case TY_RUNE:
        put_utf8(b, w_lo(reg_w(p)));
        return;
    case TY_FLOAT: {
        char tmp[64];
        fmt_float(tmp, reg_f(p), TYPE(bt)->bits);
        buf_puts(b, tmp);
        return;
    }
    case TY_ERROR: {
        U32 id = w_lo(reg_w(p));
        if (id < irm.nerr)
            buf_putn(b, (const char *)irm.data + irm.err_name[id], irm.err_name_len[id]);
        return;
    }
    case TY_ENUM: {
        U32 i;
        W64 v = reg_w(p);
        for (i = 0; i < TYPE(bt)->b; i++)
            if (WEQ(wnorm(w_from_u64(tt.fields[TYPE(bt)->a + i].val), kind_of(t)), v)) {
                buf_puts(b, intern_str(&prog.ctx.names, tt.fields[TYPE(bt)->a + i].name).p);
                return;
            }
        w_dec(b, v, ir_int_signed(t));
        return;
    }
    default:
        buf_putc(b, '<');
        buf_puts(b, type_str(t));
        buf_putc(b, '>');
    }
}

static void format_msg(Interp *I, Buf *b, U32 site, const U32 *args, U32 nargs, U8 *fp)
{
    IrSite *s = &irm.sites[site];
    const char *f = (const char *)irm.data + s->fmt;
    U32 i, next = 0;
    for (i = 0; i < s->fmt_len; i++) {
        if (f[i] != '%') {
            buf_putc(b, f[i]);
        } else if (i + 1 < s->fmt_len && f[i + 1] == '%') {
            buf_putc(b, '%');
            i++;
        } else if (next < nargs) {
            U32 t = args[2 * next + 1];
            const U8 *p = fp + args[2 * next];
            if (TKIND(type_base(t)) == TY_STRING) {
                W64 len = rd64(p + 16);
                if (!WZ(len)) {
                    U8 *m = ref_mem(I, p, w_lo(len), site);
                    buf_putn(b, (const char *)m, w_lo(len));
                }
            } else {
                fmt_value(b, t, p);
            }
            next++;
        }
    }
}

/* ---- prepared code ---- */

enum XOp {
    X_NOP, X_K, X_KF, X_COPYK, X_ZERO, X_MOV, X_MOVN,
    X_ADD, X_SUB, X_MUL, X_DIV, X_REM, X_NEG, X_ADDW, X_SUBW, X_MULW,
    X_AND, X_OR, X_XOR, X_SHL, X_SHR, X_NOT, X_LNOT, X_ABS, X_MIN, X_MAX,
    X_ADDC, X_SUBC, X_MULC,
    X_FADD, X_FSUB, X_FMUL, X_FDIV, X_FNEG, X_FABS, X_FMIN, X_FMAX,
    X_EQ, X_NE, X_LT, X_LE, X_GT, X_GE,
    X_FEQ, X_FNE, X_FLT, X_FLE, X_FGT, X_FGE,
    X_STREQ, X_REFEQ,
    X_ITOI, X_TRUNC, X_ITOF, X_FTOI, X_FTOF, X_ITOE, X_TORUNE, X_BITIF, X_BITFI,
    X_EXT_I, X_EXT_F, X_EXT_N, X_INS_I, X_INS_F, X_INS_N,
    X_EXTI_I, X_EXTI_F, X_EXTI_N, X_INSI_I, X_INSI_F, X_INSI_N,
    X_CHKGEN, X_LD_I, X_LD_F, X_LD_N, X_ST_I, X_ST_F, X_ST_N, X_STZ,
    X_REFOFF, X_REFIDX, X_SUBSLICE, X_FRAMEREF, X_MKANY,
    X_CHKB, X_CHKS, X_CHKSTRB, X_CHK, X_CHKTID, X_TRAP,
    X_CALL, X_CALLI, X_CALLF, X_INTRIN, X_DSTORE,
    X_FENTER, X_FEXIT, X_ZONEB, X_ZONEE, X_COUNT, X_JMP, X_BR, X_SWITCH, X_RET, X_UNREACH
};

static U32 xlist(XFunc *f, U32 n)
{
    U32 at = f->nx;
    if (f->nx + n > f->capx)
        f->x = (U32 *)grow_array(f->x, &f->capx, f->nx + n, sizeof(U32));
    f->nx += n;
    return at;
}

static U32 xk(XFunc *f, W64 v)
{
    if (f->nk + 1 > f->capk)
        f->k = (W64 *)grow_array(f->k, &f->capk, f->nk + 1, sizeof(W64));
    f->k[f->nk] = v;
    return f->nk++;
}

static U32 xkf(XFunc *f, double v)
{
    if (f->nkf + 1 > f->capkf)
        f->kf = (double *)grow_array(f->kf, &f->capkf, f->nkf + 1, sizeof(double));
    f->kf[f->nkf] = v;
    return f->nkf++;
}

static U32 xbytes(XFunc *f, U32 n)
{
    U32 at = (f->nbytes + 7) & ~(U32)7;
    if (at + n + 8 > f->capbytes)
        f->bytes = (U8 *)grow_array(f->bytes, &f->capbytes, at + n + 8, 1);
    memset(f->bytes + at, 0, n);
    f->nbytes = at + n;
    return at;
}

static U32 rsize(U32 t)
{
    int c = ir_class(t);
    if (c != RC_AGG)
        return SLOT;
    return (ir_size(t) + 7) & ~(U32)7;
}

/* Relocated bytes of blob bi into dst. */
static void blob_bytes(U32 bi, U8 *dst)
{
    IrBlob *b = &irm.blobs[bi];
    U32 i;
    memcpy(dst, irm.blobdata + b->off, b->size);
    for (i = 0; i < b->nrelocs; i++) {
        IrReloc *r = &irm.relocs[b->reloc0 + i];
        switch (r->kind) {
        case RELOC_STR:
            static_str_ref(dst + r->at, r->target, r->len);
            break;
        case RELOC_FN:
            wr64(dst + r->at, vaddr(SEG_CODE, r->target));
            break;
        case RELOC_POISON_PTR:
            poison_ref(dst + r->at);
            break;
        default:
            wr64(dst + r->at, vaddr(SEG_CODE, 0));
        }
    }
}

static double f_round(double d, U32 bits)
{
    if (bits == 32) {
        if (d > FLT_MAX || d < -FLT_MAX) {
            /* rounds to FLT_MAX below the halfway point (spec 7.9) */
            double lim = (double)FLT_MAX + ldexp(1.0, 103);
            if (d != d || d >= lim || d <= -lim)
                return d != d ? d : d > 0 ? HUGE_VAL : -HUGE_VAL;
            return d > 0 ? FLT_MAX : -FLT_MAX;
        }
        return (double)(float)d;
    }
    return d;
}

static U32 x_func_type_list_entry(U32 l, U32 i)
{
    return LIST_AT(l, i);
}

XFunc *xfunc(Interp *I, U32 irf);

static void prepare(Interp *I, XFunc *f)
{
    IrFunc *fn = &irm.funcs[f->irf];
    U32 *ro, r, off = 0, i, b, first, n;
    fn = &irm.funcs[f->irf];
    static_sync(I);
    ro = (U32 *)xmalloc((fn->nregs + 1) * sizeof(U32));
    ro[0] = 0;
    for (r = 1; r <= fn->nregs; r++) {
        ro[r] = off;
        off += rsize(IR_REGTYPE(f->irf, r));
    }
    f->frame = (off + 15) & ~(U32)15;
    if (f->frame == 0)
        f->frame = 16;
    f->nparams = fn->nparams;
    f->nres = fn->nres;
    f->poff = (U32 *)xmalloc((fn->nparams + 1) * 2 * sizeof(U32));
    f->psize = f->poff + fn->nparams + 1;
    for (i = 0; i < fn->nparams; i++) {
        f->poff[i] = ro[i + 1];
        f->psize[i] = rsize(IR_REGTYPE(f->irf, i + 1));
    }
    n = 0;
    for (b = 0; b < fn->nblocks; b++)
        n += irm.blocks[fn->block0 + b].n;
    f->ncode = n;
    f->code = (XIns *)xmalloc((n + 1) * sizeof(XIns));
    first = fn->nblocks ? irm.blocks[fn->block0].first : 0;
    for (i = 0; i < n; i++) {
        IrIns *in = &irm.ins[first + i];
        XIns *x = &f->code[i];
        U32 t = in->type, dt = in->dst && in->op != IR_CALL && in->op != IR_CALLI && in->op != IR_CALLF &&
                                     in->op != IR_INTRIN ? IR_REGTYPE(f->irf, in->dst) : 0;
        int dc = dt ? ir_class(dt) : RC_AGG;
        memset(x, 0, sizeof *x);
        x->d = in->dst && dt ? ro[in->dst] : 0;
        x->e = in->site;
        switch (in->op) {
        case IR_NOP:
            x->op = X_NOP;
            break;
        case IR_CONST:
            if (dc == RC_FLOAT) {
                U64 bits = irm.consts[in->a];
                U8 tb[8];
                wr64(tb, w_from_u64(bits));
                x->op = X_KF;
                x->a = xkf(f, f_round(rdf(tb, 64), TYPE(type_base(dt))->bits));
            } else {
                x->op = X_K;
                x->a = xk(f, wnorm(w_from_u64(irm.consts[in->a]), kind_of(dt)));
            }
            break;
        case IR_FUNC:
            x->op = X_K;
            x->a = xk(f, vaddr(SEG_CODE, in->a));
            break;
        case IR_BLOB: case IR_STR: case IR_ZERO: {
            U32 sz = ir_size(dt), at;
            if (in->op == IR_ZERO && ir_zero_is_bytes(dt)) {
                x->op = X_ZERO;
                x->c = rsize(dt);
                break;
            }
            at = xbytes(f, sz < 24 ? 24 : sz);
            if (in->op == IR_STR)
                static_str_ref(f->bytes + at, in->a, in->b);
            else
                blob_bytes(in->op == IR_ZERO ? ir_zero_blob(dt) : in->a, f->bytes + at);
            if (dc == RC_INT) {
                x->op = X_K;
                x->a = xk(f, wnorm(rdn(f->bytes + at, sz), kind_of(dt)));
            } else if (dc == RC_FLOAT) {
                x->op = X_KF;
                x->a = xkf(f, rdf(f->bytes + at, sz * 8));
            } else {
                x->op = X_COPYK;
                x->a = at;
                x->c = sz;
            }
            break;
        }
        case IR_MOV: {
            U32 st = IR_REGTYPE(f->irf, in->a);
            int sc = ir_class(st);
            x->a = ro[in->a];
            if (sc == dc) {
                x->op = dc == RC_AGG ? X_MOVN : X_MOV;
                x->c = rsize(dt);
            } else if (sc == RC_AGG && dc == RC_INT) {
                x->op = X_EXT_I;
                x->x = (U16)kind_of(dt);
                x->c = ir_size(dt);
            } else if (sc == RC_INT && dc == RC_AGG) {
                x->op = X_INS_I;
                x->d = ro[in->dst];
                x->c = ir_size(st);
            } else {
                x->op = X_MOVN;
                x->c = SLOT;
            }
            break;
        }
        case IR_ADD: case IR_SUB: case IR_MUL: case IR_DIV: case IR_REM: case IR_NEG:
        case IR_ADDW: case IR_SUBW: case IR_MULW: case IR_AND: case IR_OR: case IR_XOR:
        case IR_SHL: case IR_SHR: case IR_NOT: case IR_LNOT: case IR_ABS: case IR_MIN: case IR_MAX: {
            static const int iop[] = { X_ADD, X_SUB, X_MUL, X_DIV, X_REM, X_NEG, X_ADDW, X_SUBW, X_MULW,
                                       X_AND, X_OR, X_XOR, X_SHL, X_SHR, X_NOT, X_LNOT, X_ABS, X_MIN, X_MAX };
            x->a = ro[in->a];
            x->b = in->b ? ro[in->b] : 0;
            if (ir_class(t) == RC_FLOAT) {
                x->x = (U16)TYPE(type_base(t))->bits;
                switch (in->op) {
                case IR_ADD: x->op = X_FADD; break;
                case IR_SUB: x->op = X_FSUB; break;
                case IR_MUL: x->op = X_FMUL; break;
                case IR_DIV: x->op = X_FDIV; break;
                case IR_NEG: x->op = X_FNEG; break;
                case IR_ABS: x->op = X_FABS; break;
                case IR_MIN: x->op = X_FMIN; break;
                case IR_MAX: x->op = X_FMAX; break;
                default: x->op = X_UNREACH;
                }
            } else {
                x->op = (U16)iop[in->op - IR_ADD];
                x->x = (U16)kind_of(t);
                if (in->op == IR_SHL || in->op == IR_SHR)
                    x->c = kind_of(IR_REGTYPE(f->irf, in->b));
            }
            break;
        }
        case IR_ADDC: case IR_SUBC: case IR_MULC:
            x->op = in->op == IR_ADDC ? X_ADDC : in->op == IR_SUBC ? X_SUBC : X_MULC;
            x->x = (U16)kind_of(t);
            x->a = ro[in->a];
            x->b = ro[in->b];
            x->c = ro[in->c];
            break;
        case IR_EQ: case IR_NE: case IR_LT: case IR_LE: case IR_GT: case IR_GE: {
            int c = ir_class(t);
            x->a = ro[in->a];
            x->b = ro[in->b];
            if (c == RC_INT) {
                x->op = (U16)(X_EQ + (in->op - IR_EQ));
                x->x = (U16)kind_of(t);
            } else if (c == RC_FLOAT) {
                x->op = (U16)(X_FEQ + (in->op - IR_EQ));
            } else if (TKIND(type_base(t)) == TY_STRING) {
                x->op = X_STREQ;
                x->x = in->op == IR_NE;
            } else {
                x->op = X_REFEQ;
                x->x = (U16)((in->op == IR_NE ? 1 : 0) | (TKIND(type_base(t)) == TY_ANY ? 2 : 0));
            }
            break;
        }
        case IR_CAST: case IR_TRUNC: case IR_BITCAST: {
            U32 st = IR_REGTYPE(f->irf, in->a);
            int sc = ir_class(st);
            U32 tb = type_base(dt);
            x->a = ro[in->a];
            if (sc == RC_AGG || dc == RC_AGG) {
                x->op = X_MOVN;
                x->c = rsize(dt);
            } else if (in->op == IR_BITCAST) {
                if (sc == RC_INT && dc == RC_FLOAT) {
                    x->op = X_BITIF;
                    x->c = TYPE(tb)->bits;
                } else if (sc == RC_FLOAT && dc == RC_INT) {
                    x->op = X_BITFI;
                    x->x = (U16)kind_of(dt);
                    x->c = TYPE(type_base(st))->bits;
                } else {
                    x->op = X_TRUNC;
                    x->x = (U16)kind_of(dt);
                }
            } else if (in->op == IR_TRUNC) {
                x->op = X_TRUNC;
                x->x = (U16)kind_of(dt);
            } else if (sc == RC_INT && dc == RC_INT) {
                x->b = kind_of(st);
                x->x = (U16)kind_of(dt);
                if (TKIND(tb) == TY_ENUM) {
                    x->op = X_ITOE;
                    x->c = tb;
                } else if (TKIND(tb) == TY_RUNE) {
                    x->op = X_TORUNE;
                } else {
                    x->op = X_ITOI;
                }
            } else if (sc == RC_INT) {
                x->op = X_ITOF;
                x->x = (U16)kind_of(st);
                x->c = TYPE(tb)->bits;
            } else if (dc == RC_INT) {
                x->op = X_FTOI;
                x->x = (U16)kind_of(dt);
                x->c = TYPE(type_base(st))->bits;
            } else {
                x->op = X_FTOF;
                x->c = TYPE(tb)->bits;
            }
            break;
        }
        case IR_EXTRACT: case IR_LOAD:
            x->a = ro[in->a];
            x->b = in->b;
            if (dc == RC_INT) {
                x->op = in->op == IR_EXTRACT ? X_EXT_I : X_LD_I;
                x->x = (U16)kind_of(dt);
                x->c = ir_size(dt);
            } else if (dc == RC_FLOAT) {
                x->op = in->op == IR_EXTRACT ? X_EXT_F : X_LD_F;
                x->c = TYPE(type_base(dt))->bits;
            } else {
                x->op = in->op == IR_EXTRACT ? X_EXT_N : X_LD_N;
                x->c = ir_size(dt);
            }
            break;
        case IR_INSERT: {
            U32 vt = IR_REGTYPE(f->irf, in->a);
            int vc = ir_class(vt);
            x->d = ro[in->dst];
            x->a = ro[in->a];
            x->b = in->b;
            if (vc == RC_INT) {
                x->op = X_INS_I;
                x->c = ir_size(vt);
            } else if (vc == RC_FLOAT) {
                x->op = X_INS_F;
                x->c = TYPE(type_base(vt))->bits;
            } else {
                x->op = X_INS_N;
                x->c = ir_size(vt);
            }
            break;
        }
        case IR_EXTRACTI: case IR_INSERTI: {
            U32 et = in->type;
            int ec = ir_class(et);
            x->d = ro[in->dst];
            x->a = ro[in->a];
            x->b = ro[in->b];
            x->e = ir_size(et);
            if (ec == RC_INT) {
                x->op = in->op == IR_EXTRACTI ? X_EXTI_I : X_INSI_I;
                x->x = (U16)kind_of(et);
                x->c = ir_size(et);
            } else if (ec == RC_FLOAT) {
                x->op = in->op == IR_EXTRACTI ? X_EXTI_F : X_INSI_F;
                x->c = TYPE(type_base(et))->bits;
            } else {
                x->op = in->op == IR_EXTRACTI ? X_EXTI_N : X_INSI_N;
                x->c = ir_size(et);
            }
            break;
        }
        case IR_STORE: {
            int vc = ir_class(t);
            x->a = ro[in->a];
            x->b = in->b;
            x->d = ro[in->c];
            if (!in->c) {
                x->op = X_STZ;
                x->c = ir_size(t);
            } else if (vc == RC_INT) {
                x->op = X_ST_I;
                x->c = ir_size(t);
            } else if (vc == RC_FLOAT) {
                x->op = X_ST_F;
                x->c = TYPE(type_base(t))->bits;
            } else {
                x->op = X_ST_N;
                x->c = ir_size(t);
            }
            break;
        }
        case IR_CHKGEN:
            x->op = X_CHKGEN;
            x->a = ro[in->a];
            break;
        case IR_REFOFF:
            x->op = X_REFOFF;
            x->a = ro[in->a];
            x->b = in->b;
            break;
        case IR_REFIDX:
            x->op = X_REFIDX;
            x->a = ro[in->a];
            x->b = ro[in->b];
            x->c = ir_size(TYPE(type_base(dt))->a);
            break;
        case IR_SUBSLICE: {
            U32 db = type_base(dt);
            x->op = X_SUBSLICE;
            x->a = ro[in->a];
            x->b = ro[in->b];
            x->c = ro[in->c];
            x->x = (U16)0;
            x->e = TKIND(db) == TY_STRING ? 1 : ir_size(TYPE(db)->a);
            break;
        }
        case IR_FRAMEREF:
            x->op = X_FRAMEREF;
            x->a = in->a;
            break;
        case IR_MKANY:
            x->op = X_MKANY;
            x->a = ro[in->a];
            x->b = in->b;
            break;
        case IR_CHKBOUNDS:
            x->op = X_CHKB;
            x->a = ro[in->a];
            x->b = ro[in->b];
            break;
        case IR_CHKSLICE:
            x->op = X_CHKS;
            x->a = ro[in->a];
            x->b = ro[in->b];
            x->c = ro[in->c];
            break;
        case IR_CHKSTRB:
            x->op = X_CHKSTRB;
            x->a = ro[in->a];
            x->b = ro[in->b];
            break;
        case IR_CHK:
            x->op = X_CHK;
            x->a = ro[in->a];
            break;
        case IR_CHKTID:
            x->op = X_CHKTID;
            x->a = ro[in->a];
            x->b = in->b;
            break;
        case IR_TRAP: {
            U32 l = in->a, k, na = l ? IR_LIST_LEN(l) : 0, at = xlist(f, 1 + 2 * na);
            f->x[at] = na;
            for (k = 0; k < na; k++) {
                f->x[at + 1 + 2 * k] = ro[IR_LIST_AT(l, k)];
                f->x[at + 2 + 2 * k] = IR_REGTYPE(f->irf, IR_LIST_AT(l, k));
            }
            x->op = X_TRAP;
            x->a = at;
            break;
        }
        case IR_CALL: case IR_CALLI: case IR_CALLF: case IR_INTRIN: {
            U32 al = in->b, rl = in->dst, na = al ? IR_LIST_LEN(al) : 0, nr = rl ? IR_LIST_LEN(rl) : 0, k;
            U32 at = xlist(f, 2 + 2 * na + 2 * nr);
            f->x[at] = na;
            for (k = 0; k < na; k++) {
                f->x[at + 1 + k] = ro[IR_LIST_AT(al, k)];
                f->x[at + 2 + na + nr + k] = IR_REGTYPE(f->irf, IR_LIST_AT(al, k));
            }
            f->x[at + 1 + na] = nr;
            for (k = 0; k < nr; k++) {
                f->x[at + 2 + na + k] = ro[IR_LIST_AT(rl, k)];
                f->x[at + 2 + 2 * na + nr + k] = IR_REGTYPE(f->irf, IR_LIST_AT(rl, k));
            }
            x->b = at;
            x->d = 0;
            /* spec 10.5: c = the detail register, d = its size (requested)
             * or U32_MAX (the caller's slot is passed on) */
            if (in->flags & IRI_DETAIL) {
                x->c = ro[IR_LIST_AT(rl, nr - 1)];
                x->d = rsize(IR_REGTYPE(f->irf, IR_LIST_AT(rl, nr - 1)));
            } else if (in->flags & IRI_DFWD) {
                x->d = U32_MAX;
            }
            if (in->op == IR_CALL) {
                x->op = X_CALL;
                x->a = in->a;
            } else if (in->op == IR_CALLI) {
                x->op = X_CALLI;
                x->a = ro[in->a];
            } else if (in->op == IR_CALLF) {
                x->op = X_CALLF;
                x->a = (U32)host_foreign_index((const char *)irm.data + in->a, in->c);
                x->c = in->a;
                x->d = in->c;
            } else {
                x->op = X_INTRIN;
                x->a = in->a;
                x->c = t;
            }
            break;
        }
        case IR_DSTORE:
            x->op = X_DSTORE;
            x->a = ro[in->a];
            x->b = rsize(in->type);
            break;
        case IR_FRAME_ENTER:
            x->op = X_FENTER;
            x->a = in->a;
            break;
        case IR_FRAME_EXIT:
            x->op = X_FEXIT;
            break;
        case IR_ZONE_BEGIN:
            x->op = X_ZONEB;
            x->a = in->a;
            x->b = in->b;
            break;
        case IR_ZONE_END:
            x->op = X_ZONEE;
            break;
        case IR_COUNT:
            x->op = X_COUNT;
            x->a = in->a;
            x->b = in->b;
            x->d = in->c ? 1 : 0;
            x->c = in->c ? ro[in->c] : 0;
            break;
        case IR_JMP:
            x->op = X_JMP;
            x->a = irm.blocks[fn->block0 + in->a].first - first;
            break;
        case IR_BR:
            x->op = X_BR;
            x->a = ro[in->a];
            x->b = irm.blocks[fn->block0 + in->b].first - first;
            x->c = irm.blocks[fn->block0 + in->c].first - first;
            break;
        case IR_SWITCH: {
            U32 l = in->b, np = l ? IR_LIST_LEN(l) / 2 : 0, k, at = xlist(f, 1 + 2 * np);
            U32 st = IR_REGTYPE(f->irf, in->a);
            f->x[at] = np;
            for (k = 0; k < np; k++) {
                f->x[at + 1 + 2 * k] = xk(f, wnorm(w_from_u64(irm.consts[IR_LIST_AT(l, 2 * k)]), kind_of(st)));
                f->x[at + 2 + 2 * k] = irm.blocks[fn->block0 + IR_LIST_AT(l, 2 * k + 1)].first - first;
            }
            x->op = X_SWITCH;
            x->a = ro[in->a];
            x->b = at;
            x->c = irm.blocks[fn->block0 + in->c].first - first;
            break;
        }
        case IR_RET: {
            U32 l = in->a, nr = l ? IR_LIST_LEN(l) : 0, k, at = xlist(f, 1 + 2 * nr);
            f->x[at] = nr;
            for (k = 0; k < nr; k++) {
                f->x[at + 1 + 2 * k] = ro[IR_LIST_AT(l, k)];
                f->x[at + 2 + 2 * k] = rsize(IR_REGTYPE(f->irf, IR_LIST_AT(l, k)));
            }
            x->op = X_RET;
            x->a = at;
            break;
        }
        default:
            x->op = X_UNREACH;
        }
    }
    free(ro);
    (void)x_func_type_list_entry;
}

XFunc *xfunc(Interp *I, U32 irf)
{
    XFunc *f;
    if (irf < I->capxf && I->xf[irf])
        return I->xf[irf];
    if (irf >= I->capxf) {
        U32 old = I->capxf;
        I->xf = (XFunc **)grow_array(I->xf, &I->capxf, irf + 1, sizeof(XFunc *));
        memset(I->xf + old, 0, (I->capxf - old) * sizeof(XFunc *));
    }
    {
        U32 need = 0;
        if (!ir_lower(irf, &need)) {
            /* not checked (yet): compile-time callers suspend on this */
            char nm[200];
            U32 n = irm.funcs[irf].name_len < 150 ? irm.funcs[irf].name_len : 150;
            memcpy(nm, irm.data + irm.funcs[irf].name, n);
            nm[n] = 0;
            I->need_func = need;
            itrap(I, "unsupported", I->cur_site, "%s is not checked yet", nm);
        }
    }
    f = (XFunc *)xmalloc(sizeof(XFunc));
    memset(f, 0, sizeof *f);
    f->irf = irf;
    prepare(I, f);
    I->xf[irf] = f;
    return f;
}

static void xfunc_free(XFunc *f)
{
    free(f->code);
    free(f->poff);
    free(f->x);
    free(f->k);
    free(f->kf);
    free(f->bytes);
    free(f);
}

/* ---- frame region ---- */

#define POOL_SIZE (1UL << 20)
#define BOX_LIMIT (POOL_SIZE + (64UL << 20))

static U32 new_frame_header(Interp *I, U32 site)
{
    U32 h = I->pool_next;
    U8 *m;
    if (h + 16 > POOL_SIZE)
        itrap(I, "frame region", site, "frame region exhausted (header pool)");
    I->pool_next += 16;
    m = I->segs[SEG_FRAME].mem + h;
    wr32(m, 1);
    wr32(m + 4, HF_FRAME);
    wr64(m + 8, WK(BOX_LIMIT - h - 16));
    return h;
}

static void frame_enter(Interp *I, Frame *fr, U32 size, U32 site)
{
    U32 d = ++I->fdepth;
    if (d >= I->capfslot) {
        U32 old = I->capfslot;
        I->fslot = (U32 *)grow_array(I->fslot, &I->capfslot, d + 1, sizeof(U32));
        memset(I->fslot + old, 0xFF, (I->capfslot - old) * sizeof(U32));
    }
    if (I->fslot[d] == U32_MAX)
        I->fslot[d] = new_frame_header(I, site);
    if (size > BOX_LIMIT - I->box_top)
        itrap(I, "frame region", site, "frame region exhausted (box stack)");
    fr->hdr = I->fslot[d];
    fr->box = I->box_top;
    I->box_top += size;
    if (I->box_top > I->segs[SEG_FRAME].size) {
        U32 n = I->segs[SEG_FRAME].size;
        while (n < I->box_top)
            n *= 2;
        seg_resize(I, SEG_FRAME, n > BOX_LIMIT ? BOX_LIMIT : n);
    }
}

static void frame_exit(Interp *I, Frame *fr)
{
    U32 d = I->fdepth--;
    U8 *m = I->segs[SEG_FRAME].mem + fr->hdr;
    U32 g = rd32(m) + 1;
    wr32(m, g);
    if (g == GEN_RETIRED)
        I->fslot[d] = U32_MAX;
    I->box_top = fr->box;
}

/* ---- intrinsics ---- */

static void str_trap_utf8(Interp *I, U32 site)
{
    itrap(I, "invalid access", site, "string is not valid UTF-8 (unsafe code broke an invariant)");
}

/* Decodes the code point at s[i] (i < len). */
static U32 utf8_at(const U8 *p, U32 n, U32 *size)
{
    U32 c = p[0], need, r, k;
    if (c < 0x80) {
        *size = 1;
        return c;
    }
    if (c >= 0xF0 && c < 0xF5) {
        need = 3;
        r = c & 0x07;
    } else if (c >= 0xE0) {
        need = 2;
        r = c & 0x0F;
    } else if (c >= 0xC2) {
        need = 1;
        r = c & 0x1F;
    } else {
        *size = 0;
        return 0;
    }
    if (need >= n || c >= 0xF5) {
        *size = 0;
        return 0;
    }
    for (k = 1; k <= need; k++) {
        if ((p[k] & 0xC0) != 0x80) {
            *size = 0;
            return 0;
        }
        r = (r << 6) | (p[k] & 0x3F);
    }
    *size = need + 1;
    return r;
}

static int fmt_f64_into(Interp *I, U8 *buf, U8 *x, U8 *res, U32 site)
{
    char t[64];
    U32 n = fmt_float(t, reg_f(x), 64), cap;
    W64 len = rd64(buf + 16);
    cap = w_hi(len) ? 0xFFFFFFFFUL : w_lo(len);
    if (n > cap)
        n = cap;
    if (n)
        memcpy(ref_mem(I, buf, n, site), t, n);
    set_reg_w(res, WK(n));
    return 1;
}

static void intrinsic(Interp *I, U32 id, U32 ty, U32 *xl, U8 *fp, U32 site)
{
    U32 na = xl[0], nr = xl[1 + na];
    U8 *a[8], *r[4];
    U32 k;
    for (k = 0; k < na && k < 8; k++)
        a[k] = fp + xl[1 + k];
    for (k = 0; k < nr && k < 4; k++)
        r[k] = fp + xl[2 + na + k];
    I->cur_site = site;
    switch (id) {
    case IN_RAW_OFFSET:
        set_reg_w(r[0], WADD(reg_w(a[0]), reg_w(a[1])));
        break;
    case IN_RAW_DIFF:
        set_reg_w(r[0], WSUB(reg_w(a[0]), reg_w(a[1])));
        break;
    case IN_RAW_LOAD: {
        U32 sz = ir_size(ty);
        U8 *m = vptr(I, reg_w(a[0]), sz);
        int c = ir_class(ty);
        if (c == RC_INT)
            set_reg_w(r[0], wnorm(rdn(m, sz), kind_of(ty)));
        else if (c == RC_FLOAT)
            set_reg_f(r[0], rdf(m, sz * 8));
        else
            memcpy(r[0], m, sz);
        break;
    }
    case IN_RAW_STORE: {
        U32 sz = ir_size(ty);
        U8 *m = vptr(I, reg_w(a[0]), sz);
        int c = ir_class(ty);
        if (c == RC_INT)
            wrn(m, reg_w(a[1]), sz);
        else if (c == RC_FLOAT)
            wrf(m, reg_f(a[1]), sz * 8);
        else
            memcpy(m, a[1], sz);
        break;
    }
    case IN_RAW_COPY: case IN_RAW_FILL: {
        W64 n = reg_w(a[2]);
        U32 len;
        if (w_is_neg(n) || w_hi(n))
            itrap(I, "invalid access", site, "raw.%s of a negative or huge size", id == IN_RAW_COPY ? "copy" : "fill");
        len = w_lo(n);
        if (len == 0)
            break;
        if (id == IN_RAW_COPY) {
            U8 *s = vptr(I, reg_w(a[1]), len), *d = vptr(I, reg_w(a[0]), len);
            memmove(d, s, len);
        } else {
            memset(vptr(I, reg_w(a[0]), len), (int)(w_lo(reg_w(a[1])) & 0xFF), len);
        }
        break;
    }
    case IN_RAW_INIT_HEADER: {
        U8 *m = vptr(I, reg_w(a[0]), 16);
        wr32(m, w_lo(reg_w(a[1])));
        wr32(m + 4, w_lo(reg_w(a[2])));
        wr64(m + 8, reg_w(a[3]));
        break;
    }
    case IN_RAW_HEADER_GEN:
        set_reg_w(r[0], WK(rd32(vptr(I, reg_w(a[0]), 16))));
        break;
    case IN_RAW_HEADER_FLAGS:
        set_reg_w(r[0], WK(rd32(vptr(I, reg_w(a[0]), 16) + 4)));
        break;
    case IN_RAW_HEADER_SIZE:
        set_reg_w(r[0], rd64(vptr(I, reg_w(a[0]), 16) + 8));
        break;
    case IN_RAW_BUMP_GEN: {
        U8 *m = vptr(I, reg_w(a[0]), 16);
        U32 g = rd32(m);
        if (g != GEN_RETIRED)
            g++;
        wr32(m, g);
        set_reg_w(r[0], WK(g != GEN_RETIRED));
        break;
    }
    case IN_RAW_MAKE_PTR: case IN_RAW_MAKE_SLICE: case IN_RAW_MAKE_STRING: {
        const U8 *b = a[0];
        W64 addr = rd64(b), hdr = rd64(b + 8), diff = WSUB(addr, hdr);
        U8 *hm = vptr(I, hdr, 16);
        if (w_hi(diff))
            itrap(I, "invalid access", site, "raw block address is more than 4 GiB after its header");
        make_ref(r[0], addr, rd32(hm), w_lo(diff));
        if (id != IN_RAW_MAKE_PTR)
            wr64(r[0] + 16, reg_w(a[1]));
        break;
    }
    case IN_RAW_BLOCK_OF: case IN_RAW_SLICE_BLOCK: case IN_RAW_STRING_BLOCK: {
        const U8 *p = a[0];
        W64 addr = rd64(p), size;
        U32 hoff = rd32(p + 12);
        if (id == IN_RAW_BLOCK_OF) {
            chkgen(I, p, site);
            size = WK(ir_size(ty));
        } else {
            W64 len = rd64(p + 16);
            U32 es = id == IN_RAW_STRING_BLOCK ? 1 : ir_size(ty);
            if (!WZ(len) && id == IN_RAW_SLICE_BLOCK)
                chkgen(I, p, site);
            size = WMUL(len, WK(es));
        }
        wr64(r[0], addr);
        wr64(r[0] + 8, WSUB(addr, WK(hoff)));
        wr64(r[0] + 16, size);
        break;
    }
    case IN_TYPE_NAME: {
        U32 tid = w_lo(reg_w(a[0]));
        if (irm.ct && tid && tid < tt.n) {
            /* compile time: type ids are type indices */
            const char *nm = type_str(tid);
            U32 len = (U32)strlen(nm);
            static_str_ref(r[0], ir_data_str(nm, len), len);
        } else if (tid < irm.ntid && irm.tname_len[tid])
            static_str_ref(r[0], irm.tname[tid], irm.tname_len[tid]);
        else if (tid == TID_HOST)
            static_str_ref(r[0], ir_data_str("host", 4), 4);
        else
            static_str_ref(r[0], 0, 0);
        static_sync(I);
        break;
    }
    case IN_ERROR_NAME: case IN_ERROR_MESSAGE: {
        U32 e = w_lo(reg_w(a[0]));
        if (e >= irm.nerr)
            e = 0;
        if (id == IN_ERROR_NAME)
            static_str_ref(r[0], irm.err_name[e], irm.err_name_len[e]);
        else
            static_str_ref(r[0], irm.err_msg[e], irm.err_msg_len[e]);
        break;
    }
    case IN_UTF8_DECODE: {
        const U8 *s = a[0];
        U32 i = w_lo(reg_w(a[1])), len = w_lo(rd64(s + 16)), size, cp;
        U8 *m = ref_mem(I, s, len, site);
        cp = utf8_at(m + i, len - i, &size);
        if (!size)
            str_trap_utf8(I, site);
        set_reg_w(r[0], WK(cp));
        set_reg_w(r[1], WK(size));
        break;
    }
    case IN_FMT_F64:
        fmt_f64_into(I, a[0], a[1], r[0], site);
        break;
    default:
        itrap(I, "internal", site, "unknown intrinsic %lu", (unsigned long)id);
    }
}

/* ---- conversions ---- */

static int is_member(U32 et, W64 v, unsigned x)
{
    U32 i;
    for (i = 0; i < TYPE(et)->b; i++)
        if (WEQ(wnorm(w_from_u64(tt.fields[TYPE(et)->a + i].val), x), v))
            return 1;
    return 0;
}

/* value of the normalised integer v (kind from) fits kind to */
static int fits(W64 v, unsigned from, unsigned to)
{
    if ((from & KSIGNED) && w_is_neg(v) && !(to & KSIGNED))
        return 0;
    if (!(from & KSIGNED) && KBITS(from) == 64 && w_is_neg(v) && (to & KSIGNED))
        return 0;
    return WEQ(wnorm(v, to), v);
}

static double w_to_f(W64 v, unsigned x, U32 bits)
{
    int neg = (x & KSIGNED) && w_is_neg(v);
    W64 m = neg ? WSUB(WK(0), v) : v;
    double d;
    if (bits == 32 && (w_hi(m) >> 21) != 0) {
        /* keep 53 significant bits with a sticky bit: one rounding only */
        unsigned sh = 0;
        W64 t = m;
        while (w_hi(t) >> 21) {
            t = WSHR(t, 1);
            sh++;
        }
        if (!WEQ(WSHL(t, sh), m))
            t = WOR(t, WK(1));
        d = ((double)w_hi(t) * 4294967296.0 + (double)w_lo(t));
        d = (double)(float)d;
        d = ldexp(d, (int)sh);
        d = (double)(float)d;
    } else {
        d = (double)w_hi(m) * 4294967296.0 + (double)w_lo(m);
        if (bits == 32)
            d = (double)(float)d;
    }
    return neg ? -d : d;
}

static W64 f_to_w(Interp *I, double d, unsigned x, U32 site, int fbits)
{
    double t, lo, hi;
    W64 m;
    int neg;
    if (d != d)
        itrap(I, "cast", site, "NaN cannot be converted to %s", kname(x));
    t = d < 0 ? ceil(d) : floor(d);
    if (x & KSIGNED) {
        hi = ldexp(1.0, (int)KBITS(x) - 1);
        lo = -hi;
    } else {
        hi = ldexp(1.0, (int)KBITS(x));
        lo = 0;
    }
    if (!(t >= lo && t < hi)) {
        char b[64];
        fmt_float(b, d, fbits);
        itrap(I, "cast", site, "%s is out of range for %s", b, kname(x));
    }
    neg = t < 0;
    if (neg)
        t = -t;
    m = w_make((U32)floor(t / 4294967296.0), (U32)fmod(t, 4294967296.0));
    return neg ? WSUB(WK(0), m) : m;
}

static U64 dbl_bits(double d)
{
    U8 b[8];
    wrf(b, d, 64);
    return w_to_u64(rd64(b));
}

/* ---- execution ---- */

#define RW(o) (*(W64 *)(fp + (o)))
#define RF(o) (*(double *)(fp + (o)))

static void step_limit(Interp *I, U32 site)
{
    itrap(I, "step limit", site, "%s execution exceeded %lu steps", I->ct ? "compile-time" : "run-time", I->max_steps);
}

static void push_frame(Interp *I, XFunc *g, U32 base, U32 site)
{
    Frame *nf;
    if (I->nframes >= I->maxframes || base + g->frame > I->capstack)
        itrap(I, "stack overflow", site, "call stack exhausted (%lu frames)", (unsigned long)I->nframes);
    nf = &I->frames[I->nframes++];
    nf->f = g;
    nf->pc = 0;
    nf->base = base;
    nf->res = 0;
    nf->hres = 0;
    nf->call_site = site;
    nf->box = nf->hdr = 0;
    nf->dslot = U32_MAX;
}

#ifdef W_COUNT
/* instrumented build (-DW_COUNT): executed instruction count, printed at exit */
static double icount;
static void print_count(void)
{
    fprintf(stderr, "instructions executed: %.0f\n", icount);
}
#endif

static void exec(Interp *I, U32 stop)
{
    Frame *fr = &I->frames[I->nframes - 1];
    XFunc *f = fr->f;
    XIns *code = f->code, *ip = code + fr->pc;
    U8 *fp = I->stack + fr->base;
    W64 *k = f->k;
    for (;;) {
        XIns *in = ip++;
#ifdef W_COUNT
        icount++;
#endif
        switch (in->op) {
        case X_NOP:
            break;
        case X_K:
            RW(in->d) = k[in->a];
            break;
        case X_KF:
            RF(in->d) = f->kf[in->a];
            break;
        case X_COPYK:
            memcpy(fp + in->d, f->bytes + in->a, in->c);
            break;
        case X_ZERO:
            memset(fp + in->d, 0, in->c);
            break;
        case X_MOV:
            memcpy(fp + in->d, fp + in->a, SLOT);
            break;
        case X_MOVN:
            memmove(fp + in->d, fp + in->a, in->c);
            break;
        case X_ADD: {
            W64 r;
            if (ovf_add(in->x, RW(in->a), RW(in->b), &r))
                goto overflow;
            RW(in->d) = r;
            break;
        }
        case X_SUB: {
            W64 r;
            if (ovf_sub(in->x, RW(in->a), RW(in->b), &r))
                goto overflow;
            RW(in->d) = r;
            break;
        }
        case X_MUL: {
            W64 r;
            if (ovf_mul(in->x, RW(in->a), RW(in->b), &r))
                goto overflow;
            RW(in->d) = r;
            break;
        }
        case X_DIV: case X_REM: {
            W64 q, rm;
            int e = idivmod(in->x, RW(in->a), RW(in->b), &q, &rm);
            if (e == 1)
                itrap(I, "division", in->e, "%s by zero", in->op == X_DIV ? "division" : "remainder");
            if (e == 2) {
                char t[24];
                itrap(I, "division", in->e, "%s %s -1 does not fit in %s", dec(RW(in->a), 1, t),
                      op_text(irm.sites[in->e].op), kname(in->x));
            }
            RW(in->d) = in->op == X_DIV ? q : rm;
            break;
        }
        case X_NEG: {
            W64 r;
            if (ovf_sub(in->x, WK(0), RW(in->a), &r))
                goto overflow;
            RW(in->d) = r;
            break;
        }
        case X_ADDW:
            RW(in->d) = wnorm(WADD(RW(in->a), RW(in->b)), in->x);
            break;
        case X_SUBW:
            RW(in->d) = wnorm(WSUB(RW(in->a), RW(in->b)), in->x);
            break;
        case X_MULW:
            RW(in->d) = wnorm(WMUL(RW(in->a), RW(in->b)), in->x);
            break;
        case X_AND:
            RW(in->d) = WAND(RW(in->a), RW(in->b));
            break;
        case X_OR:
            RW(in->d) = WOR(RW(in->a), RW(in->b));
            break;
        case X_XOR:
            RW(in->d) = WXOR(RW(in->a), RW(in->b));
            break;
        case X_SHL: case X_SHR: {
            W64 n = RW(in->b);
            U32 bits = KBITS(in->x);
            if (w_hi(n) || w_lo(n) >= bits) {
                char t[24];
                itrap(I, "shift", in->e, "shift count %s is out of range for %s", dec(n, (in->c & KSIGNED) != 0, t),
                      kname(in->x));
            }
            if (in->op == X_SHL)
                RW(in->d) = wnorm(WSHL(RW(in->a), w_lo(n)), in->x);
            else if (in->x & KSIGNED)
                RW(in->d) = wsar(RW(in->a), w_lo(n));
            else
                RW(in->d) = WSHR(RW(in->a), w_lo(n));
            break;
        }
        case X_NOT:
            RW(in->d) = wnorm(WNOT(RW(in->a)), in->x);
            break;
        case X_LNOT:
            RW(in->d) = WK(WZ(RW(in->a)));
            break;
        case X_ABS: {
            W64 v = RW(in->a), r;
            if ((in->x & KSIGNED) && w_is_neg(v)) {
                if (ovf_sub(in->x, WK(0), v, &r))
                    goto overflow;
                v = r;
            }
            RW(in->d) = v;
            break;
        }
        case X_MIN: case X_MAX: {
            W64 a = RW(in->a), b = RW(in->b);
            int lt = (in->x & KSIGNED) ? WLTS(a, b) : WLTU(a, b);
            RW(in->d) = (in->op == X_MIN) == lt ? a : b;
            break;
        }
        case X_ADDC: case X_SUBC: case X_MULC: {
            W64 r;
            int o = in->op == X_ADDC ? ovf_add(in->x, RW(in->a), RW(in->b), &r)
                  : in->op == X_SUBC ? ovf_sub(in->x, RW(in->a), RW(in->b), &r)
                                     : ovf_mul(in->x, RW(in->a), RW(in->b), &r);
            RW(in->d) = wnorm(r, in->x);
            RW(in->c) = WK(!o);
            break;
        }
        case X_FADD:
            RF(in->d) = f_round(RF(in->a) + RF(in->b), in->x);
            break;
        case X_FSUB:
            RF(in->d) = f_round(RF(in->a) - RF(in->b), in->x);
            break;
        case X_FMUL:
            RF(in->d) = f_round(RF(in->a) * RF(in->b), in->x);
            break;
        case X_FDIV: {
            double a = RF(in->a), b = RF(in->b), r;
            if (b == 0.0) {
                if (a != a || a == 0.0)
                    r = HUGE_VAL - HUGE_VAL;
                else
                    r = ((a < 0) != (dbl_bits(b).hi >> 31 != 0)) ? -HUGE_VAL : HUGE_VAL;
            } else {
                r = a / b;
            }
            RF(in->d) = f_round(r, in->x);
            break;
        }
        case X_FNEG:
            RF(in->d) = -RF(in->a);
            break;
        case X_FABS:
            RF(in->d) = fabs(RF(in->a));
            break;
        case X_FMIN:
            RF(in->d) = flt_minmax_a(RF(in->a), RF(in->b), 0) ? RF(in->a) : RF(in->b);
            break;
        case X_FMAX:
            RF(in->d) = flt_minmax_a(RF(in->a), RF(in->b), 1) ? RF(in->a) : RF(in->b);
            break;
        case X_EQ:
            RW(in->d) = WK(WEQ(RW(in->a), RW(in->b)));
            break;
        case X_NE:
            RW(in->d) = WK(!WEQ(RW(in->a), RW(in->b)));
            break;
        case X_LT:
            RW(in->d) = WK((in->x & KSIGNED) ? WLTS(RW(in->a), RW(in->b)) : WLTU(RW(in->a), RW(in->b)));
            break;
        case X_LE:
            RW(in->d) = WK(!((in->x & KSIGNED) ? WLTS(RW(in->b), RW(in->a)) : WLTU(RW(in->b), RW(in->a))));
            break;
        case X_GT:
            RW(in->d) = WK((in->x & KSIGNED) ? WLTS(RW(in->b), RW(in->a)) : WLTU(RW(in->b), RW(in->a)));
            break;
        case X_GE:
            RW(in->d) = WK(!((in->x & KSIGNED) ? WLTS(RW(in->a), RW(in->b)) : WLTU(RW(in->a), RW(in->b))));
            break;
        case X_FEQ:
            RW(in->d) = WK(RF(in->a) == RF(in->b));
            break;
        case X_FNE:
            RW(in->d) = WK(RF(in->a) != RF(in->b));
            break;
        case X_FLT:
            RW(in->d) = WK(RF(in->a) < RF(in->b));
            break;
        case X_FLE:
            RW(in->d) = WK(RF(in->a) <= RF(in->b));
            break;
        case X_FGT:
            RW(in->d) = WK(RF(in->a) > RF(in->b));
            break;
        case X_FGE:
            RW(in->d) = WK(RF(in->a) >= RF(in->b));
            break;
        case X_STREQ: {
            U8 *a = fp + in->a, *b = fp + in->b;
            W64 la = rd64(a + 16), lb = rd64(b + 16);
            int eq = WEQ(la, lb);
            if (eq && !WZ(la)) {
                U32 n = w_lo(la);
                U8 *pa = ref_mem(I, a, n, in->e), *pb = ref_mem(I, b, n, in->e);
                eq = memcmp(pa, pb, n) == 0;
            }
            RW(in->d) = WK(eq != (in->x != 0));
            break;
        }
        case X_REFEQ: {
            U8 *a = fp + in->a, *b = fp + in->b;
            int eq = memcmp(a, b, 8) == 0 && (!(in->x & 2) || memcmp(a + 16, b + 16, 4) == 0);
            RW(in->d) = WK(eq != ((in->x & 1) != 0));
            break;
        }
        case X_ITOI: {
            W64 v = RW(in->a);
            if (!fits(v, in->b, in->x)) {
                char t[24];
                itrap(I, "cast", in->e, "%s does not fit in %s", dec(v, (in->b & KSIGNED) != 0, t), kname(in->x));
            }
            RW(in->d) = v;
            break;
        }
        case X_TRUNC:
            RW(in->d) = wnorm(RW(in->a), in->x);
            break;
        case X_ITOE: {
            W64 v = RW(in->a);
            if (!fits(v, in->b, in->x) || !is_member(in->c, wnorm(v, in->x), in->x)) {
                char t[24];
                itrap(I, "cast", in->e, "%s is not a value of enum %.200s", dec(v, (in->b & KSIGNED) != 0, t),
                      type_str(in->c));
            }
            RW(in->d) = v;
            break;
        }
        case X_TORUNE: {
            W64 v = RW(in->a);
            U32 lo = w_lo(v);
            if (!fits(v, in->b, 32) || lo > 0x10FFFF || (lo >= 0xD800 && lo <= 0xDFFF)) {
                char t[24];
                itrap(I, "cast", in->e, "%s is not a Unicode scalar value", dec(v, (in->b & KSIGNED) != 0, t));
            }
            RW(in->d) = v;
            break;
        }
        case X_ITOF:
            RF(in->d) = w_to_f(RW(in->a), in->x, in->c);
            break;
        case X_FTOI:
            RW(in->d) = f_to_w(I, RF(in->a), in->x, in->e, (int)in->c);
            break;
        case X_FTOF:
            RF(in->d) = f_round(RF(in->a), in->c);
            break;
        case X_BITIF: {
            U8 t[8];
            wr64(t, RW(in->a));
            RF(in->d) = rdf(t, in->c);
            break;
        }
        case X_BITFI: {
            U8 t[8];
            memset(t, 0, 8);
            wrf(t, RF(in->a), in->c);
            RW(in->d) = wnorm(rd64(t), in->x);
            break;
        }
        case X_EXT_I:
            RW(in->d) = wnorm(rdn(fp + in->a + in->b, in->c), in->x);
            break;
        case X_EXT_F:
            RF(in->d) = rdf(fp + in->a + in->b, in->c);
            break;
        case X_EXT_N:
            memmove(fp + in->d, fp + in->a + in->b, in->c);
            break;
        case X_INS_I:
            wrn(fp + in->d + in->b, RW(in->a), in->c);
            break;
        case X_INS_F:
            wrf(fp + in->d + in->b, RF(in->a), in->c);
            break;
        case X_INS_N:
            memmove(fp + in->d + in->b, fp + in->a, in->c);
            break;
        case X_EXTI_I:
            RW(in->d) = wnorm(rdn(fp + in->a + w_lo(RW(in->b)) * in->e, in->c), in->x);
            break;
        case X_EXTI_F:
            RF(in->d) = rdf(fp + in->a + w_lo(RW(in->b)) * in->e, in->c);
            break;
        case X_EXTI_N:
            memmove(fp + in->d, fp + in->a + w_lo(RW(in->b)) * in->e, in->c);
            break;
        case X_INSI_I:
            wrn(fp + in->d + w_lo(RW(in->b)) * in->e, RW(in->a), in->c);
            break;
        case X_INSI_F:
            wrf(fp + in->d + w_lo(RW(in->b)) * in->e, RF(in->a), in->c);
            break;
        case X_INSI_N:
            memmove(fp + in->d + w_lo(RW(in->b)) * in->e, fp + in->a, in->c);
            break;
        case X_CHKGEN: {
#if W_NATIVE64
            U8 *ref = fp + in->a;
            W64 addr = rd64(ref);
            U32 gen = rd32(ref + 8), hoff = rd32(ref + 12), s = w_hi(addr - hoff), o = w_lo(addr - hoff);
            if (s < I->nsegs && o <= I->segs[s].size && I->segs[s].size - o >= 16 && I->segs[s].mem &&
                rd32(I->segs[s].mem + o) == gen)
                break;
#endif
            chkgen(I, fp + in->a, in->e);
            break;
        }
        case X_LD_I:
            I->cur_site = in->e;
            RW(in->d) = wnorm(rdn(vptr(I, WADD(rd64(fp + in->a), WK(in->b)), in->c), in->c), in->x);
            break;
        case X_LD_F:
            I->cur_site = in->e;
            RF(in->d) = rdf(vptr(I, WADD(rd64(fp + in->a), WK(in->b)), in->c / 8), in->c);
            break;
        case X_LD_N:
            I->cur_site = in->e;
            memcpy(fp + in->d, vptr(I, WADD(rd64(fp + in->a), WK(in->b)), in->c), in->c);
            break;
        case X_ST_I:
            I->cur_site = in->e;
            wrn(vptr(I, WADD(rd64(fp + in->a), WK(in->b)), in->c), RW(in->d), in->c);
            break;
        case X_ST_F:
            I->cur_site = in->e;
            wrf(vptr(I, WADD(rd64(fp + in->a), WK(in->b)), in->c / 8), RF(in->d), in->c);
            break;
        case X_ST_N:
            I->cur_site = in->e;
            memmove(vptr(I, WADD(rd64(fp + in->a), WK(in->b)), in->c), fp + in->d, in->c);
            break;
        case X_STZ:
            I->cur_site = in->e;
            if (in->c)
                memset(vptr(I, WADD(rd64(fp + in->a), WK(in->b)), in->c), 0, in->c);
            break;
        case X_REFOFF: {
            U8 *s = fp + in->a, *d = fp + in->d;
            make_ref(d, WADD(rd64(s), WK(in->b)), rd32(s + 8), rd32(s + 12) + in->b);
            break;
        }
        case X_REFIDX: {
            U8 *s = fp + in->a, *d = fp + in->d;
            U32 delta = w_lo(RW(in->b)) * in->c;
            make_ref(d, WADD(rd64(s), WK(delta)), rd32(s + 8), rd32(s + 12) + delta);
            break;
        }
        case X_SUBSLICE: {
            U8 *s = fp + in->a, *d = fp + in->d;
            W64 lo = RW(in->b), hi = RW(in->c);
            U32 delta = w_lo(lo) * in->e;
            make_ref(d, WADD(rd64(s), WK(delta)), rd32(s + 8), rd32(s + 12) + delta);
            wr64(d + 16, WSUB(hi, lo));
            break;
        }
        case X_FRAMEREF: {
            U32 at = fr->box + in->a;
            make_ref(fp + in->d, vaddr(SEG_FRAME, at), rd32(I->segs[SEG_FRAME].mem + fr->hdr), at - fr->hdr);
            break;
        }
        case X_MKANY:
            memmove(fp + in->d, fp + in->a, 16);
            wr32(fp + in->d + 16, in->b);
            wr32(fp + in->d + 20, 0);
            break;
        case X_CHKB: {
            W64 i = RW(in->a), n = RW(in->b);
            if (!WLTU(i, n)) {
                char t1[24], t2[24];
                itrap(I, "bounds", in->e, "index %s out of range for length %s", dec(i, 1, t1), dec(n, 1, t2));
            }
            break;
        }
        case X_CHKS: {
            W64 lo = RW(in->a), hi = RW(in->b), n = RW(in->c);
            if (WLTS(lo, WK(0)) || WLTS(hi, lo) || WLTS(n, hi)) {
                char t1[24], t2[24], t3[24];
                itrap(I, "bounds", in->e, "slice %s..%s out of range for length %s", dec(lo, 1, t1), dec(hi, 1, t2),
                      dec(n, 1, t3));
            }
            break;
        }
        case X_CHKSTRB: {
            U8 *s = fp + in->a;
            W64 i = RW(in->b), len = rd64(s + 16);
            if (WLTU(i, len)) {
                U8 *m = ref_mem(I, s, w_lo(len), in->e);
                if ((m[w_lo(i)] & 0xC0) == 0x80)
                    itrap(I, "string boundary", in->e, "index %lu is not on a code point boundary",
                          (unsigned long)w_lo(i));
            }
            break;
        }
        case X_CHK:
            if (WZ(RW(in->a))) {
                int sk = irm.sites[in->e].kind;
                const char *m = sk == SITE_ASSERT ? "assertion failed"
                              : sk == SITE_AUDIT ? "audit failed"
                              : sk == SITE_REQUIRES ? "precondition failed"
                              : sk == SITE_ENSURES ? "postcondition failed"
                              : sk == SITE_UNWRAP ? "unwrap of none"
                              : sk == SITE_PLACEHOLDER ? "return with _ and an ok error"
                              : "check failed";
                itrap(I, site_kind_name(sk), in->e, "%s", m);
            }
            break;
        case X_CHKTID: {
            U32 tid = rd32(fp + in->a + 16);
            if (tid != in->b) {
                const char *have = tid == TID_HOST ? "host" : tid < irm.ntid && irm.tname_len[tid] ? "" : "?";
                Buf b;
                b.p = 0;
                b.n = b.cap = 0;
                buf_puts(&b, "any holds ");
                if (*have || tid >= irm.ntid)
                    buf_puts(&b, have);
                else
                    buf_putn(&b, (const char *)irm.data + irm.tname[tid], irm.tname_len[tid]);
                buf_puts(&b, ", not ");
                if (in->b < irm.ntid)
                    buf_putn(&b, (const char *)irm.data + irm.tname[in->b], irm.tname_len[in->b]);
                buf_putc(&b, 0);
                {
                    char t[300];
                    sprintf(t, "%.290s", b.p);
                    buf_free(&b);
                    itrap(I, "any type", in->e, "%s", t);
                }
            }
            break;
        }
        case X_TRAP: {
            U32 *xl = f->x + in->a, sk = irm.sites[in->e].kind;
            Buf b;
            b.p = 0;
            b.n = b.cap = 0;
            format_msg(I, &b, in->e, xl + 1, xl[0], fp);
            buf_putc(&b, 0);
            {
                char t[520];
                sprintf(t, "%.500s", b.p);
                buf_free(&b);
                itrap(I, site_kind_name((int)sk), in->e, "%s", t);
            }
            break;
        }
        case X_CALL: case X_CALLI: {
            U32 *xl = f->x + in->b, na = xl[0], i, base, irf;
            XFunc *g;
            if (I->max_steps && ++I->steps > I->max_steps)
                step_limit(I, in->e);
            if (in->op == X_CALL) {
                irf = in->a;
            } else {
                W64 fv = RW(in->a);
                if (w_hi(fv) != SEG_CODE || w_lo(fv) == 0)
                    itrap(I, w_lo(fv) == 0 && w_hi(fv) == SEG_CODE ? "poison" : "invalid access", in->e,
                          w_lo(fv) == 0 ? "call of a poison function" : "call of an invalid function value");
                irf = w_lo(fv);
                if (irf & HOSTBIT) {
                    U8 *ha[16], *hr[8];
                    U32 nr = xl[1 + na];
                    U32 hi = irf & ~HOSTBIT;
                    if (hi >= host_nfns)
                        itrap(I, "invalid access", in->e, "call of an invalid function value");
                    for (i = 0; i < na && i < 16; i++)
                        ha[i] = fp + xl[1 + i];
                    if (in->d && in->d != U32_MAX)
                        nr--;
                    for (i = 0; i < nr && i < 7; i++)
                        hr[i] = fp + xl[2 + na + i];
                    /* spec 10.5: hr[nr] is the detail slot or 0 */
                    hr[i] = 0;
                    if (in->d == U32_MAX) {
                        if (fr->dslot != U32_MAX)
                            hr[i] = I->stack + fr->dslot;
                    } else if (in->d) {
                        memset(fp + in->c, 0, in->d);
                        hr[i] = fp + in->c;
                    }
                    fr->pc = (U32)(ip - code);
                    I->cur_site = in->e;
                    host_fns[hi](I, ha, hr);
                    fr = &I->frames[I->nframes - 1];
                    break;
                }
                if (irf >= irm.nfuncs)
                    itrap(I, "invalid access", in->e, "call of an invalid function value");
            }
            g = irf < I->capxf && I->xf[irf] ? I->xf[irf] : (I->cur_site = in->e, xfunc(I, irf));
            base = fr->base + f->frame;
            fr->pc = (U32)(ip - code);
            {
                /* spec 10.5: the callee's detail slot */
                U32 ds = U32_MAX;
                if (in->d == U32_MAX) {
                    ds = fr->dslot;
                } else if (in->d) {
                    memset(fp + in->c, 0, in->d);
                    ds = (U32)(fp - I->stack) + in->c;
                }
                push_frame(I, g, base, in->e);
                I->frames[I->nframes - 1].dslot = ds;
            }
            fr = &I->frames[I->nframes - 1];
            fr->res = in->b + 1 + na;
            {
                U8 *nfp = I->stack + base;
                for (i = 0; i < na; i++)
                    memcpy(nfp + g->poff[i], fp + xl[1 + i], g->psize[i]);
                fp = nfp;
            }
            f = g;
            code = f->code;
            ip = code;
            k = f->k;
            break;
        }
        case X_CALLF: {
            U32 *xl = f->x + in->b, na = xl[0], i;
            U8 *ha[16];
            if (in->a == U32_MAX) {
                char nm[128];
                U32 n = in->d < 100 ? in->d : 100;
                memcpy(nm, irm.data + in->c, n);
                nm[n] = 0;
                itrap(I, "unsupported", in->e, "foreign function \"%s\" is not available in the interpreter", nm);
            }
            for (i = 0; i < na && i < 16; i++)
                ha[i] = fp + xl[1 + i];
            I->cur_site = in->e;
            host_foreign_call(I, (int)in->a, ha, xl[1 + na] ? fp + xl[2 + na] : 0);
            break;
        }
        case X_INTRIN:
            intrinsic(I, in->a, in->c, f->x + in->b, fp, in->e);
            break;
        case X_DSTORE:
            if (fr->dslot != U32_MAX)
                memcpy(I->stack + fr->dslot, fp + in->a, in->b);
            break;
        case X_FENTER:
            frame_enter(I, fr, in->a, fr->call_site);
            break;
        case X_FEXIT:
            frame_exit(I, fr);
            break;
        /* instr.ct: compile-time evaluation records nothing */
        case X_ZONEB:
            if (!I->ct)
                instr_zone_begin((const char *)irm.data + in->a, in->b);
            break;
        case X_ZONEE:
            if (!I->ct)
                instr_zone_end();
            break;
        case X_COUNT:
            if (!I->ct)
                instr_count((const char *)irm.data + in->a, in->b, in->d ? w_to_u64(RW(in->c)) : U64_ONE);
            break;
        case X_JMP:
            if (I->max_steps && ++I->steps > I->max_steps)
                step_limit(I, 0);
            ip = code + in->a;
            break;
        case X_BR:
            if (I->max_steps && ++I->steps > I->max_steps)
                step_limit(I, 0);
            ip = code + (WZ(RW(in->a)) ? in->c : in->b);
            break;
        case X_SWITCH: {
            U32 *xl = f->x + in->b, n = xl[0], i, to = in->c;
            W64 v = RW(in->a);
            for (i = 0; i < n; i++)
                if (WEQ(k[xl[1 + 2 * i]], v)) {
                    to = xl[2 + 2 * i];
                    break;
                }
            ip = code + to;
            break;
        }
        case X_RET: {
            U32 *xl = f->x + in->a, n = xl[0], i;
            Frame *cf;
            if (fr->hres) {
                for (i = 0; i < n; i++)
                    memcpy(fr->hres[i], fp + xl[1 + 2 * i], xl[2 + 2 * i]);
                I->nframes--;
                if (I->nframes == stop)
                    return;
                fatal("interpreter: host frame below the stop depth");
            }
            cf = &I->frames[I->nframes - 2];
            {
                U32 *rl = cf->f->x + fr->res;
                U8 *cfp = I->stack + cf->base;
                for (i = 0; i < n && i < rl[0]; i++)
                    memcpy(cfp + rl[1 + i], fp + xl[1 + 2 * i], xl[2 + 2 * i]);
                fp = cfp;
            }
            I->nframes--;
            if (I->nframes == stop)
                return;
            fr = cf;
            f = fr->f;
            code = f->code;
            ip = code + fr->pc;
            k = f->k;
            break;
        }
        case X_UNREACH:
        default:
            itrap(I, "internal", 0, "reached unreachable code in %.*s", (int)irm.funcs[f->irf].name_len,
                  (const char *)irm.data + irm.funcs[f->irf].name);
        }
        continue;
    overflow:
        {
            IrSite *s = &irm.sites[in->e];
            itrap(I, "overflow", in->e, "result of %s does not fit in %s", s->op == T_MINUS && in->op == X_NEG ? "unary -" :
                  in->op == X_ABS ? "abs" : op_text(s->op), kname(in->x));
        }
    }
}

/* ---- entry points ---- */

static U8 *no_results[1];

void interp_invoke(Interp *I, W64 fv, U8 **args, U8 **res)
{
    U32 irf, i, base;
    XFunc *g;
    if (w_hi(fv) != SEG_CODE || w_lo(fv) == 0)
        itrap(I, w_lo(fv) == 0 ? "poison" : "invalid access", I->cur_site,
              w_lo(fv) == 0 ? "call of a poison function" : "call of an invalid function value");
    irf = w_lo(fv);
    if (irf & HOSTBIT) {
        if ((irf & ~HOSTBIT) >= host_nfns)
            itrap(I, "invalid access", I->cur_site, "call of an invalid function value");
        host_fns[irf & ~HOSTBIT](I, args, res);
        return;
    }
    if (irf >= irm.nfuncs)
        itrap(I, "invalid access", I->cur_site, "call of an invalid function value");
    g = xfunc(I, irf);
    base = I->nframes ? I->frames[I->nframes - 1].base + I->frames[I->nframes - 1].f->frame : 0;
    push_frame(I, g, base, I->cur_site);
    I->frames[I->nframes - 1].hres = res ? res : no_results;
    for (i = 0; i < g->nparams; i++)
        memcpy(I->stack + base + g->poff[i], args[i], g->psize[i]);
    {
        U32 save = I->cur_site;
        exec(I, I->nframes - 1);
        I->cur_site = save;
    }
}

static void reset_after_trap(Interp *I)
{
    U32 d;
    for (d = I->fdepth; d > 0; d--) {
        U8 *m = I->segs[SEG_FRAME].mem + I->fslot[d];
        U32 g = rd32(m) + 1;
        wr32(m, g);
        if (g == GEN_RETIRED)
            I->fslot[d] = U32_MAX;
    }
    I->fdepth = 0;
    I->box_top = POOL_SIZE;
    I->nframes = 0;
}

int interp_protect(Interp *I, U32 irf, U8 **args, U8 **res)
{
    jmp_buf jb, *saved = I->jb;
    U32 nf = I->nframes;
    I->jb = &jb;
    if (setjmp(jb)) {
        I->jb = saved;
        if (saved)
            longjmp(*saved, 1);
        reset_after_trap(I);
        (void)nf;
        return 0;
    }
    interp_invoke(I, vaddr(SEG_CODE, irf), args, res);
    I->jb = saved;
    return 1;
}

Interp *interp_new(void)
{
    Interp *I = (Interp *)xmalloc(sizeof(Interp));
#ifdef W_COUNT
    static int registered;
    if (!registered++)
        atexit(print_count);
#endif
    if (host_le < 0)
        host_check();
    memset(I, 0, sizeof *I);
    seg_new(I, SGK_NONE, 0);
    seg_new(I, SGK_CODE, 0);
    seg_new(I, SGK_STATIC, ST_DATA);
    seg_new(I, SGK_FRAME, POOL_SIZE + 65536);
    seg_new(I, SGK_HOST, 16);
    I->box_top = POOL_SIZE;
    I->pool_next = 0;
    I->host_next = 16;
    /* poison header (gen 0, STATIC|POISON, 64 zero bytes) */
    wr32(I->segs[SEG_STATIC].mem + 4, HF_STATIC | HF_POISON);
    wr64(I->segs[SEG_STATIC].mem + 8, WK(64));
    wr32(I->segs[SEG_HOST].mem + 4, HF_STATIC);
    static_sync(I);
    I->capstack = 32UL << 20;
    I->stack = (U8 *)calloc(I->capstack, 1);
    I->maxframes = 100000;
    I->frames = (Frame *)xmalloc(I->maxframes * sizeof(Frame));
    if (!I->stack)
        fatal("out of memory");
    return I;
}

void interp_free(Interp *I)
{
    U32 i;
    for (i = 0; i < I->nsegs; i++)
        free(I->segs[i].mem);
    free(I->segs);
    for (i = 0; i < I->capxf; i++)
        if (I->xf[i])
            xfunc_free(I->xf[i]);
    free(I->xf);
    free(I->stack);
    free(I->frames);
    free(I->fslot);
    buf_free(&I->report);
    buf_free(&I->cap_out);
    free(I);
}

/* ---- compile-time results -> checker values (stage 3b) ---- */

static U32 val_from_mem(Interp *I, U32 t, const U8 *p, int *bad);

static U32 val_scalar(Interp *I, U32 t, W64 v, int *bad)
{
    U32 b = type_base(t);
    switch (TKIND(b)) {
    case TY_BOOL:
        return val_bool(!WZ(v));
    case TY_ERROR: {
        U32 id = w_lo(v);
        return val_simple(VK_ERROR, TID_ERROR, id && id <= prog.nerrors ? prog.error_syms[id - 1] : 0, 0);
    }
    case TY_FN: {
        U32 irf = w_lo(v);
        if (w_hi(v) != SEG_CODE || irf == 0 || (irf & HOSTBIT) || irf >= irm.nfuncs || !irm.funcs[irf].func) {
            *bad = 1;
            return 0;
        }
        return val_simple(VK_FN, t, irm.funcs[irf].func, 0);
    }
    case TY_RAWPTR:
        *bad = 1;
        return 0;
    case TY_TYPE:
        /* type values are type indices (compile-time module) */
        return VAL_OF_TYPE(w_lo(v));
    default:
        (void)I;
        return val_int(t, w_to_u64(v));
    }
}

static U32 val_from_mem(Interp *I, U32 t, const U8 *p, int *bad)
{
    U32 b = type_base(t), i;
    int c = ir_class(t);
    if (c == RC_INT)
        return val_scalar(I, t, wnorm(rdn(p, ir_size(t)), kind_of(t)), bad);
    if (c == RC_FLOAT)
        return val_float(t, rdf(p, ir_size(t) * 8));
    switch (TKIND(b)) {
    case TY_STRING: {
        W64 len = rd64(p + 16);
        U8 *m;
        if (WZ(len))
            return val_string_copy("", 0);
        if (w_hi(len)) {
            *bad = 1;
            return 0;
        }
        m = ref_mem(I, p, w_lo(len), I->cur_site);
        return val_string_copy((const char *)m, w_lo(len));
    }
    case TY_OPT: {
        U32 pt = TYPE(b)->a;
        int niche = ir_opt_niche(b), some;
        if (niche == 1)
            some = !WZ(rd64(p));
        else if (niche == 2)
            some = !WEQ(rd64(p + 16), WNOT(WK(0)));
        else
            some = p[ir_size(pt)] != 0;
        if (!some)
            return val_simple(VK_NULL, t, 0, 0);
        return val_simple(VK_SOME, t, val_from_mem(I, pt, p, bad), 0);
    }
    case TY_STRUCT: case TY_ARRAY: {
        U32 n = TKIND(b) == TY_STRUCT ? TYPE(b)->b : (U32)u64_to_ul(TYPE(b)->len), *items, l;
        items = (U32 *)xmalloc((n + 1) * sizeof(U32));
        for (i = 0; i < n && !*bad; i++) {
            if (TKIND(b) == TY_STRUCT) {
                Field *f = &tt.fields[TYPE(b)->a + i];
                items[i] = val_from_mem(I, f->type, p + (U32)u64_to_ul(f->val), bad);
            } else {
                items[i] = val_from_mem(I, TYPE(b)->a, p + i * ir_size(TYPE(b)->a), bad);
            }
        }
        l = *bad ? 0 : val_list(items, n);
        free(items);
        return *bad ? 0 : val_simple(VK_AGG, t, l, n);
    }
    case TY_UNION: {
        U32 tag = TYPE(b)->c == TID_U16 ? (U32)(p[0] | (p[1] << 8)) : p[0], pt;
        if (tag >= TYPE(b)->b) {
            *bad = 1;
            return 0;
        }
        pt = tt.fields[TYPE(b)->a + tag].type;
        return val_simple(VK_UNION, t, tag, pt ? val_from_mem(I, pt, p + ir_union_payload_off(b), bad) : 0);
    }
    default:
        /* references, slices, any: they would point into compile-time memory */
        *bad = 1;
        return 0;
    }
}

int interp_to_val(Interp *I, U32 type, const U8 *reg, U32 *val)
{
    jmp_buf jb, *saved = I->jb;
    int bad = 0;
    U8 tmp[16];
    I->jb = &jb;
    if (setjmp(jb)) {
        I->jb = saved;
        reset_after_trap(I);
        return 0;
    }
    if (ir_class(type) == RC_INT) {
        memset(tmp, 0, sizeof tmp);
        wrn(tmp, reg_w(reg), ir_size(type));
        *val = val_from_mem(I, type, tmp, &bad);
    } else if (ir_class(type) == RC_FLOAT) {
        *val = val_float(type, f_round(reg_f(reg), TYPE(type_base(type))->bits));
    } else {
        *val = val_from_mem(I, type, reg, &bad);
    }
    I->jb = saved;
    if (bad) {
        I->report.n = 0;
        buf_puts(&I->report, "a compile-time value of type ");
        buf_puts(&I->report, type_str(type));
        buf_puts(&I->report, " cannot be materialised (it holds a reference into compile-time memory)\n");
        return -1;
    }
    return 1;
}

int interp_eval(Interp *I, U32 irf, U32 type, U32 *val)
{
    U8 res[4096];
    U8 *rp[1];
    if (type != TID_VOID && ir_size(type) > sizeof res) {
        I->report.n = 0;
        buf_puts(&I->report, "compile-time result too large\n");
        return -1;
    }
    rp[0] = res;
    I->need_func = 0;
    if (!interp_protect(I, irf, 0, type == TID_VOID ? 0 : rp))
        return I->need_func ? 2 : 0;
    if (type == TID_VOID) {
        *val = 0;
        return 1;
    }
    return interp_to_val(I, type, res, val);
}

const char *interp_report(Interp *I, U32 *len)
{
    *len = I->report.n;
    return I->report.p ? I->report.p : "";
}

U32 interp_need(Interp *I)
{
    return I->need_func;
}

const char *interp_trap_kind(Interp *I)
{
    return I->trap_kind ? I->trap_kind : "";
}

const char *interp_trap_msg(Interp *I)
{
    return I->trap_msg;
}

U32 interp_trap_site(Interp *I)
{
    return I->trap_site;
}

void interp_set_ct(Interp *I)
{
    I->ct = 1;
}

unsigned long interp_run_steps;

void interp_set_step_limit(Interp *I, unsigned long steps)
{
    I->max_steps = steps;
    I->steps = 0;
}

/* w eval-consts: evaluates the initialiser of every root-module constant
 * in the interpreter, with folding disabled, and compares the result with
 * the checker's constant value (a differential test of the interpreter
 * against the constant folder). */
extern int ir_lower_nofold;

int interp_eval_consts(void)
{
    Interp *I = interp_new();
    U32 s, bad = 0;
    Buf out, a, b;
    out.p = a.p = b.p = 0;
    out.n = out.cap = a.n = a.cap = b.n = b.cap = 0;
    ir_lower_nofold = 1;
    for (s = 1; s < prog.nsyms; s++) {
        Sym *sy = &prog.syms[s];
        File *f;
        U32 init, irf, v = 0;
        int rc;
        Val *cv;
        if (sy->kind != SK_CONST || sy->module != 0 || !(sy->flags & SF_GLOBAL) || !sy->val ||
            VAL_IS_TYPE(sy->val))
            continue;
        f = prog.files[sy->file];
        if (f->ast.nodes[sy->node].kind != N_CONST || !(init = f->ast.nodes[sy->node].c))
            continue;
        cv = VAL(sy->val);
        if (cv->kind == VK_FN || cv->kind == VK_FOREIGN)
            continue;
        irf = ir_thunk(sy->file, f->ann, init, sy->type);
        rc = interp_eval(I, irf, sy->type, &v);
        buf_puts(&out, intern_str(&prog.ctx.names, sy->name).p);
        a.n = b.n = 0;
        dump_val(&a, sy->val);
        if (rc == 1) {
            dump_val(&b, v);
            if (a.n == b.n && memcmp(a.p, b.p, a.n) == 0) {
                buf_puts(&out, " = ");
                buf_putn(&out, a.p, a.n);
            } else {
                bad++;
                buf_puts(&out, ": MISMATCH checker ");
                buf_putn(&out, a.p, a.n);
                buf_puts(&out, ", interpreter ");
                buf_putn(&out, b.p, b.n);
            }
            buf_putc(&out, '\n');
        } else {
            bad++;
            buf_puts(&out, ": interpreter failed (checker ");
            buf_putn(&out, a.p, a.n);
            buf_puts(&out, ")\n");
            buf_putn(&out, I->report.p, I->report.n);
        }
    }
    ir_lower_nofold = 0;
    fwrite(out.p, 1, out.n, stdout);
    buf_free(&out);
    buf_free(&a);
    buf_free(&b);
    interp_free(I);
    return bad ? 1 : 0;
}

/* ---- w run / w test ---- */

static U32 find_main(void)
{
    U32 s = mod_lookup(0, intern_cstr(&prog.ctx.names, "main"));
    Val *v;
    if (!s || !prog.syms[s].val || VAL_IS_TYPE(prog.syms[s].val))
        return 0;
    v = VAL(prog.syms[s].val);
    if (v->kind != VK_FN)
        return 0;
    return v->u.r.a;
}

static U32 extra_site(U32 file, U32 off, U32 irf, int kind)
{
    IrSite *s;
    if (irm.nsites + 1 > irm.capsites)
        irm.sites = (IrSite *)grow_array(irm.sites, &irm.capsites, irm.nsites + 1, sizeof(IrSite));
    s = &irm.sites[irm.nsites];
    memset(s, 0, sizeof *s);
    s->kind = (U8)kind;
    s->file = file;
    s->off = off;
    s->func = irf;
    return irm.nsites++;
}

static U32 func_site(U32 func, U32 irf, int kind)
{
    Func *fu = &prog.funcs[func];
    File *f = prog.files[fu->file];
    U32 n = fu->node;
    if (fu->sym)
        return extra_site(fu->file, f->toks[prog.syms[fu->sym].tok].off, irf, kind);
    return extra_site(fu->file, f->toks[f->ast.nodes[n].tok].off, irf, kind);
}

static int protected_system(Interp *I, int argc, char **argv, int test, U8 *sys)
{
    jmp_buf jb;
    I->jb = &jb;
    if (setjmp(jb)) {
        I->jb = 0;
        return 0;
    }
    host_system(I, argc, argv, test, sys);
    I->jb = 0;
    return 1;
}

static void exit_code_trap(Interp *I, U32 func, U32 irf, W64 v)
{
    jmp_buf jb;
    char t[24];
    I->jb = &jb;
    if (setjmp(jb) == 0)
        itrap(I, "exit code", func_site(func, irf, SITE_EXIT), "main returned %s, outside 0...255", dec(v, 1, t));
    I->jb = 0;
}

static int fail_run(Interp *I)
{
    fflush(stdout);
    fwrite(I->report.p, 1, I->report.n, stderr);
    fflush(stderr);
    instr_write();              /* trap.path.report: after the report */
    host_close_files(I);
    interp_free(I);
    return 134;
}

int interp_main(int argc, char **argv)
{
    Interp *I;
    U32 func = find_main(), irf;
    U8 sys[16], res[16];
    U8 *args[1], *rp[1];
    int rc;
    W64 v;
    if (!func)
        fatal("no main function");
    irf = ir_func_of(func);
    I = interp_new();
    interp_set_step_limit(I, interp_run_steps);
    instr_begin();
    if (!protected_system(I, argc, argv, 0, sys))
        return fail_run(I);
    args[0] = sys;
    rp[0] = res;
    if (!interp_protect(I, irf, args, rp))
        return fail_run(I);
    v = reg_w(res);
    if (w_is_neg(v) || w_hi(v) || w_lo(v) > 255) {
        exit_code_trap(I, func, irf, v);
        return fail_run(I);
    }
    rc = (int)w_lo(v);
    fflush(stdout);
    fflush(stderr);
    instr_write();              /* entry.main.exit_flush */
    host_close_files(I);
    interp_free(I);
    return rc;
}

static void print_leaks(Interp *I, Buf *out, U32 owner)
{
    U32 s, n = 0;
    for (s = SEG_FIRST_HEAP; s < I->nsegs; s++)
        if (I->segs[s].kind == SGK_HEAP && !I->segs[s].freed && I->segs[s].owner == owner)
            n++;
    if (!n)
        return;
    buf_puts(out, "leak: ");
    buf_putul(out, (unsigned long)n);
    buf_puts(out, n == 1 ? " allocation was not freed\n" : " allocations were not freed\n");
    for (s = SEG_FIRST_HEAP; s < I->nsegs; s++) {
        Seg *sg = &I->segs[s];
        if (sg->kind == SGK_HEAP && !sg->freed && sg->owner == owner) {
            buf_puts(out, "  ");
            buf_putul(out, (unsigned long)(sg->size - sg->start));
            buf_puts(out, " bytes allocated at ");
            format_site(out, sg->site);
            if (sg->site) {
                buf_puts(out, " in ");
                put_fname(out, irm.sites[sg->site].func);
            }
            buf_putc(out, '\n');
        }
    }
}

static int leaks(Interp *I, U32 owner)
{
    U32 s;
    for (s = SEG_FIRST_HEAP; s < I->nsegs; s++)
        if (I->segs[s].kind == SGK_HEAP && !I->segs[s].freed && I->segs[s].owner == owner)
            return 1;
    return 0;
}

static U32 test_func(U32 sym)
{
    U32 i;
    for (i = 1; i < prog.nfuncs; i++)
        if ((prog.funcs[i].flags & FN_F_TEST) && prog.funcs[i].node == prog.syms[sym].node &&
            prog.funcs[i].file == prog.syms[sym].file)
            return i;
    return 0;
}

InstrOptions instr_opts;

/* test.run.select: --all runs modules in canonical-path order, tests in
 * source order within a module */
static int cmp_test_order(const void *a, const void *b)
{
    U32 x = *(const U32 *)a, y = *(const U32 *)b;
    U32 mx = prog.syms[prog.tests[x]].module, my = prog.syms[prog.tests[y]].module;
    if (mx != my) {
        int c = strcmp(module_display(mx), module_display(my));
        if (c)
            return c;
        return mx < my ? -1 : 1;
    }
    return x < y ? -1 : x > y ? 1 : 0;
}

int interp_tests(int all)
{
    Interp *I = interp_new();
    U32 t, pass = 0, fail = 0, *order;
    Buf out;
    interp_set_step_limit(I, interp_run_steps);
    out.p = 0;
    out.n = out.cap = 0;
    order = (U32 *)xmalloc((prog.ntests + 1) * sizeof(U32));
    for (t = 0; t < prog.ntests; t++)
        order[t] = t;
    if (all)
        qsort(order, prog.ntests, sizeof(U32), cmp_test_order);
    instr_begin();
    for (t = 0; t < prog.ntests; t++) {
        U32 sym = prog.tests[order[t]], func = test_func(sym), irf, owner;
        int ok, leaked = 0;
        U8 sys[16];
        U8 *args[1];
        if (!func || (all ? prog.mods[prog.syms[sym].module].is_std : prog.syms[sym].module != 0))
            continue;
        irf = ir_func_of(func);
        owner = ++I->owner;
        I->capture = 1;
        I->cap_out.n = 0;
        put_fname(&out, irf);
        buf_puts(&out, " ... ");
        args[0] = sys;
        ok = protected_system(I, 0, 0, 1, sys);
        if (ok)
            ok = interp_protect(I, irf, args, 0);
        if (ok && leaks(I, owner))
            leaked = 1;
        if (ok && !leaked) {
            buf_puts(&out, "ok\n");
            pass++;
        } else {
            buf_puts(&out, "FAIL\n");
            if (!ok)
                buf_putn(&out, I->report.p, I->report.n);
            else
                print_leaks(I, &out, owner);
            if (I->cap_out.n) {
                buf_puts(&out, "--- output\n");
                buf_putn(&out, I->cap_out.p, I->cap_out.n);
                if (I->cap_out.p[I->cap_out.n - 1] != '\n')
                    buf_putc(&out, '\n');
                buf_puts(&out, "---\n");
            }
            fail++;
        }
        host_close_files(I);
        fwrite(out.p, 1, out.n, stdout);
        fflush(stdout);
        out.n = 0;
    }
    printf("%lu passed, %lu failed\n", (unsigned long)pass, (unsigned long)fail);
    fflush(stdout);
    instr_write();              /* instr.out.when: after all tests */
    free(order);
    buf_free(&out);
    interp_free(I);
    return fail ? 1 : 0;
}
