/* value.c - see value.h. */
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "value.h"
#include "token.h"

ValTab vt;

void values_init(void)
{
    memset(&vt, 0, sizeof vt);
    vt.v = (Val *)grow_array(0, &vt.cap, 1024, sizeof(Val));
    memset(&vt.v[0], 0, sizeof(Val));
    vt.n = 1;
    vt.list = (U32 *)grow_array(0, &vt.caplist, 64, sizeof(U32));
    vt.nlist = 1;
    vt.strs = (Str *)grow_array(0, &vt.capstrs, 64, sizeof(Str));
    vt.nstrs = 1;
    vt.strs[0].p = "";
    vt.strs[0].len = 0;
}

void values_free(void)
{
    free(vt.v);
    free(vt.list);
    free(vt.strs);
    arena_free(&vt.arena);
    memset(&vt, 0, sizeof vt);
}

static U32 new_val(int kind, U32 type)
{
    Val *v;
    if (vt.n == vt.cap)
        vt.v = (Val *)grow_array(vt.v, &vt.cap, vt.n + 1, sizeof(Val));
    v = &vt.v[vt.n];
    memset(v, 0, sizeof *v);
    v->kind = (U8)kind;
    v->type = type;
    return vt.n++;
}

U32 val_int(U32 type, U64 bits)
{
    U32 v = new_val(VK_INT, type);
    vt.v[v].u.i = bits;
    return v;
}

U32 val_float(U32 type, double f)
{
    U32 v = new_val(VK_FLOAT, type);
    vt.v[v].u.f = f;
    return v;
}

U32 val_bool(int b)
{
    U32 v = new_val(VK_BOOL, 2 /* TID_BOOL */);
    vt.v[v].u.i = b ? U64_ONE : U64_ZERO;
    return v;
}

U32 val_string(Str s)
{
    U32 v, i;
    if (vt.nstrs == vt.capstrs)
        vt.strs = (Str *)grow_array(vt.strs, &vt.capstrs, vt.nstrs + 1, sizeof(Str));
    i = vt.nstrs++;
    vt.strs[i] = s;
    v = new_val(VK_STRING, 14 /* TID_STRING */);
    vt.v[v].u.r.a = i;
    return v;
}

U32 val_string_copy(const char *p, U32 len)
{
    Str s;
    s.p = arena_dup(&vt.arena, p, len);
    s.len = len;
    return val_string(s);
}

U32 val_simple(int kind, U32 type, U32 a, U32 b)
{
    U32 v = new_val(kind, type);
    vt.v[v].u.r.a = a;
    vt.v[v].u.r.b = b;
    return v;
}

U32 val_list(const U32 *items, U32 n)
{
    U32 start = vt.nlist;
    if (vt.nlist + n > vt.caplist)
        vt.list = (U32 *)grow_array(vt.list, &vt.caplist, vt.nlist + n, sizeof(U32));
    if (n)
        memcpy(vt.list + start, items, n * sizeof(U32));
    vt.nlist += n;
    return start;
}

/* ---- integer arithmetic ---- */

U64 vint_norm(U64 v, int bits, int sgn)
{
    if (bits >= 64)
        return v;
    return sgn ? i64_trunc(v, (unsigned)bits) : u64_trunc(v, (unsigned)bits);
}

int vint_fits(U64 v, int vsigned, int bits, int sgn)
{
    if (vsigned && i64_is_neg(v))
        return sgn && i64_fits_bits(v, (unsigned)bits);
    if (sgn)
        return u64_fits_bits(v, (unsigned)(bits - 1));
    return u64_fits_bits(v, (unsigned)bits);
}

static int fits_norm(U64 r, int bits, int sgn)
{
    if (bits >= 64)
        return 1;
    return sgn ? i64_fits_bits(r, (unsigned)bits) : u64_fits_bits(r, (unsigned)bits);
}

int vint_cmp(U64 a, U64 b, int sgn)
{
    return sgn ? i64_cmp(a, b) : u64_cmp(a, b);
}

int vint_binop(int op, U64 a, U64 b, int bits, int sgn, int bsgn, U64 *r)
{
    int ovf = 0, rc;
    U64 q, rem;
    switch (op) {
    case T_PLUS:
        ovf = sgn ? i64_add_ovf(a, b, r) : u64_add_ovf(a, b, r);
        break;
    case T_MINUS:
        ovf = sgn ? i64_sub_ovf(a, b, r) : u64_sub_ovf(a, b, r);
        break;
    case T_STAR:
        ovf = sgn ? i64_mul_ovf(a, b, r) : u64_mul_ovf(a, b, r);
        break;
    case T_PLUSPCT:
        *r = vint_norm(u64_add(a, b), bits, sgn);
        return VOP_OK;
    case T_MINUSPCT:
        *r = vint_norm(u64_sub(a, b), bits, sgn);
        return VOP_OK;
    case T_STARPCT:
        *r = vint_norm(u64_mul(a, b), bits, sgn);
        return VOP_OK;
    case T_SLASH: case T_PERCENT:
        if (u64_is_zero(b))
            return VOP_DIVZERO;
        if (sgn) {
            rc = i64_divmod(a, b, &q, &rem);
            if (rc < 0)
                return VOP_OVERFLOW;
        } else {
            u64_divmod(a, b, &q, &rem);
        }
        *r = op == T_SLASH ? q : rem;
        if (op == T_SLASH && !fits_norm(q, bits, sgn))
            return VOP_OVERFLOW;
        if (op == T_PERCENT && sgn && !fits_norm(q, bits, sgn))
            return VOP_OVERFLOW;     /* MIN % -1 traps like MIN / -1 */
        return VOP_OK;
    case T_AMP:
        *r = u64_and(a, b);
        return VOP_OK;
    case T_PIPE:
        *r = u64_or(a, b);
        return VOP_OK;
    case T_CARET:
        *r = u64_xor(a, b);
        return VOP_OK;
    case T_SHL: case T_SHR:
        if ((bsgn && i64_is_neg(b)) || !u64_fits_bits(b, 7) || u64_to_ul(b) >= (unsigned long)bits)
            return VOP_SHIFT;
        if (op == T_SHL)
            *r = vint_norm(u64_shl(a, (unsigned)u64_to_ul(b)), bits, sgn);
        else
            *r = sgn ? i64_sar(a, (unsigned)u64_to_ul(b)) : u64_shr(a, (unsigned)u64_to_ul(b));
        return VOP_OK;
    default:
        return VOP_OVERFLOW;
    }
    if (ovf || !fits_norm(*r, bits, sgn))
        return VOP_OVERFLOW;
    return VOP_OK;
}

int vint_neg(U64 a, int bits, int sgn, U64 *r)
{
    if (!sgn) {
        *r = U64_ZERO;
        return u64_is_zero(a) ? VOP_OK : VOP_OVERFLOW;
    }
    if (i64_neg_ovf(a, r) || !fits_norm(*r, bits, sgn))
        return VOP_OVERFLOW;
    return VOP_OK;
}

U64 vint_not(U64 a, int bits, int sgn)
{
    return vint_norm(u64_not(a), bits, sgn);
}

double u64_to_double(U64 v, int sgn)
{
    if (sgn && i64_is_neg(v)) {
        U64 m = i64_neg(v);     /* MIN stays MIN, read as unsigned 2^63 */
        return -((double)m.hi * 4294967296.0 + (double)m.lo);
    }
    return (double)v.hi * 4294967296.0 + (double)v.lo;
}

int double_to_int(double d, int bits, int sgn, U64 *r)
{
    double t, lim, hi, lo;
    int neg;
    if (d != d)
        return 0;
    t = d < 0 ? -floor(-d) : floor(d);
    neg = t < 0;
    if (neg)
        t = -t;
    /* magnitude limit: 2^bits (unsigned), 2^(bits-1) (signed) */
    lim = ldexp(1.0, sgn ? bits - 1 : bits);
    if (neg && !sgn && t != 0)
        return 0;
    if (neg ? t > lim : t >= lim)
        return 0;
    hi = floor(t / 4294967296.0);
    lo = t - hi * 4294967296.0;
    *r = u64_make((unsigned long)hi, (unsigned long)lo);
    if (neg)
        *r = i64_neg(*r);
    return 1;
}

static int flt_neg(double a)
{
    static const double negz = -0.0;
    return a < 0 || (a == 0 && memcmp(&a, &negz, sizeof a) == 0);
}

int flt_minmax_a(double a, double b, int is_max)
{
    if (a != a)
        return 1;
    if (b != b)
        return 0;
    if (a < b)
        return !is_max;
    if (b < a)
        return is_max;
    return is_max ? !flt_neg(a) : flt_neg(a);
}
