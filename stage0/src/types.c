/* types.c - see types.h. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "types.h"

TypeTab tt;
void (*type_name_hook)(U32 t, Buf *out);

/* ---- storage ---- */

static U32 new_type(int kind)
{
    Type *ty;
    if (tt.n == tt.cap)
        tt.types = (Type *)grow_array(tt.types, &tt.cap, tt.n + 1, sizeof(Type));
    ty = &tt.types[tt.n];
    memset(ty, 0, sizeof *ty);
    ty->kind = (U8)kind;
    return tt.n++;
}

static void set_prim(U32 t, int kind, int bits, int flags, U32 size, U32 align)
{
    Type *ty;
    U32 got = new_type(kind);
    if (got != t)
        fatal("type table initialisation out of order");
    ty = TYPE(t);
    ty->bits = (U8)bits;
    ty->flags = (U16)(flags | TFL_LAYOUT | TFL_COMPLETE);
    ty->size = u64_from_ul(size);
    ty->align = align;
}

static U32 hash_mix(U32 h, U32 v)
{
    h ^= v & 0xFFFFFFFFUL;
    h = (h * 16777619UL) & 0xFFFFFFFFUL;
    h ^= h >> 15;
    return h & 0xFFFFFFFFUL;
}

static U32 type_hash(U32 t)
{
    Type *ty = TYPE(t);
    U32 h = 2166136261UL, i;
    h = hash_mix(h, ty->kind);
    h = hash_mix(h, ty->flags & (TFL_UNSAFE | TFL_VARIADIC | TFL_SIGNED));
    h = hash_mix(h, ty->bits);
    if (ty->kind == TY_FN || ty->kind == TY_TUPLE) {
        for (i = 0; i <= LIST_LEN(ty->a); i++)
            h = hash_mix(h, tt.lists[ty->a + i]);
        if (ty->kind == TY_FN) {
            for (i = 0; i <= LIST_LEN(ty->b); i++)
                h = hash_mix(h, tt.lists[ty->b + i] + 7);
            h = hash_mix(h, ty->c);
        }
    } else {
        h = hash_mix(h, ty->a);
        h = hash_mix(h, ty->len.hi);
        h = hash_mix(h, ty->len.lo);
    }
    return h;
}

static int list_eq(U32 a, U32 b)
{
    U32 i;
    if (LIST_LEN(a) != LIST_LEN(b))
        return 0;
    for (i = 0; i < LIST_LEN(a); i++)
        if (LIST_AT(a, i) != LIST_AT(b, i))
            return 0;
    return 1;
}

static int type_eq(U32 x, U32 y)
{
    Type *a = TYPE(x), *b = TYPE(y);
    if (a->kind != b->kind || a->bits != b->bits ||
        (a->flags & (TFL_UNSAFE | TFL_VARIADIC | TFL_SIGNED)) != (b->flags & (TFL_UNSAFE | TFL_VARIADIC | TFL_SIGNED)))
        return 0;
    if (a->kind == TY_FN)
        return list_eq(a->a, b->a) && list_eq(a->b, b->b) && a->c == b->c;
    if (a->kind == TY_TUPLE)
        return list_eq(a->a, b->a);
    return a->a == b->a && u64_eq(a->len, b->len);
}

static void htab_insert(U32 t)
{
    U32 i = type_hash(t) & tt.hmask;
    while (tt.htab[i])
        i = (i + 1) & tt.hmask;
    tt.htab[i] = t;
    tt.hcount++;
}

static void htab_grow(void)
{
    U32 *old = tt.htab, oldmask = tt.hmask, i;
    tt.hmask = tt.hmask ? tt.hmask * 2 + 1 : 1023;
    tt.htab = (U32 *)xmalloc((tt.hmask + 1) * sizeof(U32));
    memset(tt.htab, 0, (tt.hmask + 1) * sizeof(U32));
    tt.hcount = 0;
    if (old) {
        for (i = 0; i <= oldmask; i++)
            if (old[i])
                htab_insert(old[i]);
        free(old);
    }
}

/* The candidate is the last type in the table; returns an existing equal
 * type (dropping the candidate) or registers the candidate. */
static U32 intern_last(U32 list_mark)
{
    U32 t = tt.n - 1, i;
    if ((tt.hcount + 1) * 2 > tt.hmask)
        htab_grow();
    i = type_hash(t) & tt.hmask;
    while (tt.htab[i]) {
        if (type_eq(tt.htab[i], t)) {
            tt.n--;
            tt.nlists = list_mark;
            return tt.htab[i];
        }
        i = (i + 1) & tt.hmask;
    }
    tt.htab[i] = t;
    tt.hcount++;
    return t;
}

/* v may point into tt.lists itself (e.g. a function's result list), so the
 * old array is freed only after v has been copied. */
static U32 make_list(const U32 *v, U32 n)
{
    U32 l = tt.nlists, i;
    if (tt.nlists + n + 1 > tt.caplists) {
        U32 cap = tt.caplists ? tt.caplists : 64, *nl;
        while (cap < tt.nlists + n + 1)
            cap *= 2;
        nl = (U32 *)xmalloc(cap * sizeof(U32));
        if (tt.nlists)
            memcpy(nl, tt.lists, tt.nlists * sizeof(U32));
        nl[l] = n;
        for (i = 0; i < n; i++)
            nl[l + 1 + i] = v[i];
        free(tt.lists);
        tt.lists = nl;
        tt.caplists = cap;
    } else {
        tt.lists[l] = n;
        for (i = 0; i < n; i++)
            tt.lists[l + 1 + i] = v[i];
    }
    tt.nlists += n + 1;
    return l;
}

void types_init(void)
{
    memset(&tt, 0, sizeof tt);
    set_prim(TID_INVALID, TY_INVALID, 0, 0, 0, 1);
    set_prim(TID_VOID, TY_VOID, 0, 0, 0, 1);
    set_prim(TID_BOOL, TY_BOOL, 8, TFL_ZEROABLE | TFL_CCOMPAT, 1, 1);
    set_prim(TID_I8, TY_INT, 8, TFL_SIGNED | TFL_ZEROABLE | TFL_CCOMPAT, 1, 1);
    set_prim(TID_I16, TY_INT, 16, TFL_SIGNED | TFL_ZEROABLE | TFL_CCOMPAT, 2, 2);
    set_prim(TID_I32, TY_INT, 32, TFL_SIGNED | TFL_ZEROABLE | TFL_CCOMPAT, 4, 4);
    set_prim(TID_I64, TY_INT, 64, TFL_SIGNED | TFL_ZEROABLE | TFL_CCOMPAT, 8, 8);
    set_prim(TID_U8, TY_INT, 8, TFL_ZEROABLE | TFL_CCOMPAT, 1, 1);
    set_prim(TID_U16, TY_INT, 16, TFL_ZEROABLE | TFL_CCOMPAT, 2, 2);
    set_prim(TID_U32, TY_INT, 32, TFL_ZEROABLE | TFL_CCOMPAT, 4, 4);
    set_prim(TID_U64, TY_INT, 64, TFL_ZEROABLE | TFL_CCOMPAT, 8, 8);
    set_prim(TID_F32, TY_FLOAT, 32, TFL_ZEROABLE | TFL_CCOMPAT, 4, 4);
    set_prim(TID_F64, TY_FLOAT, 64, TFL_ZEROABLE | TFL_CCOMPAT, 8, 8);
    set_prim(TID_RUNE, TY_RUNE, 32, TFL_ZEROABLE, 4, 4);
    set_prim(TID_STRING, TY_STRING, 0, TFL_ZEROABLE, 24, 8);
    set_prim(TID_ERROR, TY_ERROR, 32, TFL_ZEROABLE, 4, 4);
    set_prim(TID_ANY, TY_ANY, 0, 0, 24, 8);
    set_prim(TID_RAWPTR, TY_RAWPTR, 0, TFL_ZEROABLE | TFL_CCOMPAT, 8, 8);
    set_prim(TID_TYPE, TY_TYPE, 0, 0, 0, 1);
    /* TypeKind: an enum built by the checker (members filled in there) */
    if (new_type(TY_ENUM) != TID_TYPEKIND)
        fatal("type table initialisation out of order");
    tt.types[TID_TYPEKIND].c = TID_U32;
    {
        U32 dummy = 0;
        tt.lists = (U32 *)grow_array(0, &tt.caplists, 256, sizeof(U32));
        make_list(&dummy, 0);   /* list 0: the empty list */
    }
    htab_grow();
}

void types_free(void)
{
    free(tt.types);
    free(tt.lists);
    free(tt.fields);
    free(tt.htab);
    free(tt.ntab);
    memset(&tt, 0, sizeof tt);
}

/* ---- constructors ---- */

U32 type_int(int bits, int is_signed)
{
    switch (bits) {
    case 8: return is_signed ? TID_I8 : TID_U8;
    case 16: return is_signed ? TID_I16 : TID_U16;
    case 32: return is_signed ? TID_I32 : TID_U32;
    default: return is_signed ? TID_I64 : TID_U64;
    }
}

static U32 unary_type(int kind, U32 elem)
{
    U32 t = new_type(kind);
    TYPE(t)->a = elem;
    return intern_last(tt.nlists);
}

U32 type_ptr(U32 elem) { return unary_type(TY_PTR, elem); }
U32 type_slice(U32 elem) { return unary_type(TY_SLICE, elem); }
U32 type_opt(U32 elem) { return unary_type(TY_OPT, elem); }

U32 type_array(U32 elem, U64 len)
{
    U32 t = new_type(TY_ARRAY);
    TYPE(t)->a = elem;
    TYPE(t)->len = len;
    return intern_last(tt.nlists);
}

U32 type_fn(const U32 *params, U32 np, const U32 *results, U32 nr, int flags)
{
    return type_fn_detail(params, np, results, nr, flags, 0);
}

U32 type_fn_detail(const U32 *params, U32 np, const U32 *results, U32 nr, int flags, U32 detail)
{
    U32 mark = tt.nlists, pl, rl, t;
    pl = make_list(params, np);
    rl = make_list(results, nr);
    t = new_type(TY_FN);
    TYPE(t)->a = pl;
    TYPE(t)->b = rl;
    TYPE(t)->flags = (U16)(flags & (TFL_UNSAFE | TFL_VARIADIC));
    TYPE(t)->c = detail;
    return intern_last(mark);
}

U32 type_tuple(const U32 *elems, U32 n)
{
    U32 mark = tt.nlists, l, t;
    l = make_list(elems, n);
    t = new_type(TY_TUPLE);
    TYPE(t)->a = l;
    return intern_last(mark);
}

static U32 nhash(U32 file, U32 node, U32 inst)
{
    return hash_mix(hash_mix(hash_mix(2166136261UL, file), node), inst);
}

static void ntab_grow(void)
{
    U32 *old = tt.ntab, oldmask = tt.nmask, i, j;
    tt.nmask = tt.nmask ? tt.nmask * 2 + 1 : 255;
    tt.ntab = (U32 *)xmalloc((tt.nmask + 1) * sizeof(U32));
    memset(tt.ntab, 0, (tt.nmask + 1) * sizeof(U32));
    if (old) {
        for (i = 0; i <= oldmask; i++) {
            U32 t = old[i];
            if (!t)
                continue;
            j = nhash(TYPE(t)->file, TYPE(t)->node, TYPE(t)->inst) & tt.nmask;
            while (tt.ntab[j])
                j = (j + 1) & tt.nmask;
            tt.ntab[j] = t;
        }
        free(old);
    }
}

U32 type_nominal(int kind, U32 file, U32 node, U32 inst, int *created)
{
    U32 i, t;
    if ((tt.ncount + 1) * 2 > tt.nmask)
        ntab_grow();
    i = nhash(file, node, inst) & tt.nmask;
    while ((t = tt.ntab[i]) != 0) {
        if (TYPE(t)->file == file && TYPE(t)->node == node && TYPE(t)->inst == inst) {
            *created = 0;
            return t;
        }
        i = (i + 1) & tt.nmask;
    }
    t = new_type(kind);
    TYPE(t)->file = file;
    TYPE(t)->node = node;
    TYPE(t)->inst = inst;
    tt.ntab[i] = t;
    tt.ncount++;
    *created = 1;
    return t;
}

U32 type_add_field(U32 name, U32 type, U64 val, U32 tok, int pub)
{
    Field *f;
    if (tt.nfields == tt.capfields)
        tt.fields = (Field *)grow_array(tt.fields, &tt.capfields, tt.nfields + 1, sizeof(Field));
    f = &tt.fields[tt.nfields];
    f->name = name;
    f->type = type;
    f->val = val;
    f->tok = tok;
    f->pub = (U32)pub;
    return tt.nfields++;
}

void type_set_members(U32 t, U32 first, U32 count)
{
    Type *ty = TYPE(t);
    ty->a = first;
    ty->b = count;
    ty->flags |= TFL_COMPLETE;
}

/* ---- queries ---- */

U32 type_base(U32 t)
{
    while (TKIND(t) == TY_DISTINCT && t != TYPE(t)->a && TYPE(t)->a)
        t = TYPE(t)->a;
    return t;
}

int type_is_integer(U32 t) { return TKIND(type_base(t)) == TY_INT; }
int type_is_float(U32 t) { return TKIND(type_base(t)) == TY_FLOAT; }
int type_is_numeric(U32 t)
{
    int k = TKIND(type_base(t));
    return k == TY_INT || k == TY_FLOAT;
}
int type_is_signed(U32 t) { return (TYPE(type_base(t))->flags & TFL_SIGNED) != 0; }
int type_int_bits(U32 t) { return TYPE(type_base(t))->bits; }

int type_is_nominal(U32 t)
{
    int k = TKIND(t);
    return k == TY_STRUCT || k == TY_ENUM || k == TY_UNION || k == TY_DISTINCT;
}

int type_contains_type(U32 t)
{
    Type *ty = TYPE(t);
    switch (ty->kind) {
    case TY_TYPE:
        return 1;
    case TY_PTR: case TY_SLICE: case TY_OPT: case TY_ARRAY:
        return type_contains_type(ty->a);
    default:
        return 0;
    }
}

/* ---- layout ---- */

static U64 align_up(U64 v, U32 a)
{
    U64 m = u64_from_ul((unsigned long)(a - 1)), r;
    u64_add_ovf(v, m, &r);
    return u64_and(r, u64_not(m));
}

/* The largest size we accept for a type: 2^62 (keeps size arithmetic and
 * size_of() results comfortably inside int). */
static int too_big(U64 v)
{
    return (v.hi & 0xC0000000UL) != 0;
}

static int lay(U32 t, U32 *blocker);

static int lay_members(U32 t, U32 *blocker)
{
    Type *ty = TYPE(t);
    U32 i, first = ty->a, n = ty->b, maxal = 1;
    U64 off = U64_ZERO, r;
    int zero = 1, rc;
    if (ty->kind == TY_STRUCT) {
        for (i = 0; i < n; i++) {
            U32 ft = tt.fields[first + i].type;
            Type *f;
            if ((rc = lay(ft, blocker)) != LAY_OK)
                return rc;
            f = TYPE(ft);
            off = align_up(off, f->align);
            tt.fields[first + i].val = off;
            if (u64_add_ovf(off, f->size, &r) || too_big(r)) {
                *blocker = t;
                return LAY_TOO_BIG;
            }
            off = r;
            if (f->align > maxal)
                maxal = f->align;
            if (!(f->flags & TFL_ZEROABLE))
                zero = 0;
        }
        ty = TYPE(t);
        ty->size = align_up(off, maxal);
        ty->align = maxal;
    } else {
        /* union: tag, then the payload area (spec 5.13) */
        U32 tag = n <= 256 ? TID_U8 : TID_U16, tagsize = n <= 256 ? 1 : 2;
        U64 maxsize = U64_ZERO, payoff;
        for (i = 0; i < n; i++) {
            U32 pt = tt.fields[first + i].type;
            Type *p;
            if (!pt)
                continue;
            if ((rc = lay(pt, blocker)) != LAY_OK)
                return rc;
            p = TYPE(pt);
            if (p->align > maxal)
                maxal = p->align;
            if (u64_cmp(p->size, maxsize) > 0)
                maxsize = p->size;
        }
        if (n > 0) {
            U32 p0 = tt.fields[first].type;
            zero = !p0 || (TYPE(p0)->flags & TFL_ZEROABLE);
        }
        payoff = align_up(u64_from_ul(tagsize), maxal);
        ty = TYPE(t);
        ty->c = tag;
        if (u64_add_ovf(payoff, maxsize, &r) || too_big(r)) {
            *blocker = t;
            return LAY_TOO_BIG;
        }
        ty->size = align_up(r, maxal > tagsize ? maxal : tagsize);
        ty->align = maxal > tagsize ? maxal : tagsize;
    }
    ty->flags = (U16)((ty->flags & ~TFL_ZEROABLE) | (zero ? TFL_ZEROABLE : 0));
    return LAY_OK;
}

static int lay(U32 t, U32 *blocker)
{
    Type *ty = TYPE(t);
    int rc = LAY_OK;
    U32 e;
    if (ty->flags & TFL_LAYOUT)
        return LAY_OK;
    switch (ty->kind) {
    case TY_TYPE: case TY_VOID: case TY_TUPLE: case TY_INVALID:
        *blocker = t;
        return LAY_COMPTIME;
    case TY_PTR:
        ty->size = u64_from_ul(16);
        ty->align = 8;
        break;
    case TY_SLICE:
        ty->size = u64_from_ul(24);
        ty->align = 8;
        ty->flags |= TFL_ZEROABLE;
        break;
    case TY_FN:
        ty->size = u64_from_ul(8);
        ty->align = 8;
        break;
    case TY_OPT: {
        U32 b;
        e = ty->a;
        if ((rc = lay(e, blocker)) != LAY_OK)
            return rc;
        ty = TYPE(t);
        b = type_base(e);
        if (TKIND(b) == TY_PTR || TKIND(b) == TY_ANY || TKIND(b) == TY_FN ||
            TKIND(b) == TY_SLICE || TKIND(b) == TY_STRING) {
            ty->size = TYPE(e)->size;
            ty->align = TYPE(e)->align;
            ty->flags |= TFL_NICHE;
        } else {
            U64 r;
            u64_add_ovf(TYPE(e)->size, U64_ONE, &r);
            ty->align = TYPE(e)->align;
            ty->size = align_up(r, ty->align);
        }
        ty->flags |= TFL_ZEROABLE;
        break;
    }
    case TY_ARRAY: {
        U64 r;
        e = ty->a;
        if ((rc = lay(e, blocker)) != LAY_OK)
            return rc;
        ty = TYPE(t);
        if (u64_mul_ovf(TYPE(e)->size, ty->len, &r) || too_big(r)) {
            *blocker = t;
            return LAY_TOO_BIG;
        }
        ty->size = r;
        ty->align = TYPE(e)->align;
        if ((TYPE(e)->flags & TFL_ZEROABLE) || u64_is_zero(ty->len))
            ty->flags |= TFL_ZEROABLE;
        break;
    }
    case TY_STRUCT: case TY_UNION:
        if (!(ty->flags & TFL_COMPLETE)) {
            *blocker = t;
            return LAY_INCOMPLETE;
        }
        if (ty->flags & TFL_LAYING) {
            *blocker = t;
            return LAY_CYCLE;
        }
        ty->flags |= TFL_LAYING;
        rc = lay_members(t, blocker);
        TYPE(t)->flags &= (U16)~TFL_LAYING;
        if (rc != LAY_OK)
            return rc;
        ty = TYPE(t);
        break;
    case TY_ENUM: {
        U32 i;
        Type *bt;
        if (!(ty->flags & TFL_COMPLETE)) {
            *blocker = t;
            return LAY_INCOMPLETE;
        }
        bt = TYPE(ty->c);
        ty->size = bt->size;
        ty->align = bt->align;
        for (i = 0; i < ty->b; i++)
            if (u64_is_zero(tt.fields[ty->a + i].val))
                ty->flags |= TFL_ZEROABLE;
        break;
    }
    case TY_DISTINCT:
        if (!(ty->flags & TFL_COMPLETE)) {
            *blocker = t;
            return LAY_INCOMPLETE;
        }
        if (ty->flags & TFL_LAYING) {
            *blocker = t;
            return LAY_CYCLE;
        }
        ty->flags |= TFL_LAYING;
        rc = lay(ty->a, blocker);
        TYPE(t)->flags &= (U16)~TFL_LAYING;
        if (rc != LAY_OK)
            return rc;
        ty = TYPE(t);
        e = ty->a;
        ty->size = TYPE(e)->size;
        ty->align = TYPE(e)->align;
        ty->flags |= TYPE(e)->flags & TFL_ZEROABLE;
        break;
    default:
        break;
    }
    TYPE(t)->flags |= TFL_LAYOUT;
    return LAY_OK;
}

int type_layout(U32 t, U32 *blocker)
{
    U32 dummy;
    return lay(t, blocker ? blocker : &dummy);
}

/* ---- C compatibility (spec 14.12) ---- */

int type_ccompat(U32 t, U32 *blocker)
{
    Type *ty = TYPE(t);
    U32 i;
    int r = 1, x;
    switch (ty->kind) {
    case TY_BOOL: case TY_INT: case TY_FLOAT: case TY_RAWPTR:
        return 1;
    case TY_ENUM:
        if (!(ty->flags & TFL_COMPLETE)) {
            *blocker = t;
            return -1;
        }
        return 1;
    case TY_ARRAY:
        return type_ccompat(ty->a, blocker);
    case TY_DISTINCT:
        if (!(ty->flags & TFL_COMPLETE)) {
            *blocker = t;
            return -1;
        }
        return type_ccompat(ty->a, blocker);
    case TY_STRUCT:
        if (!(ty->flags & TFL_COMPLETE)) {
            *blocker = t;
            return -1;
        }
        if (ty->flags & TFL_CCVISIT)
            return 1;
        ty->flags |= TFL_CCVISIT;
        for (i = 0; i < ty->b && r == 1; i++) {
            x = type_ccompat(tt.fields[ty->a + i].type, blocker);
            if (x != 1)
                r = x;
        }
        TYPE(t)->flags &= (U16)~TFL_CCVISIT;
        return r;
    case TY_FN:
        if (!(ty->flags & TFL_UNSAFE) || LIST_LEN(ty->b) > 1 || (ty->flags & TFL_VARIADIC))
            return 0;
        for (i = 0; i < LIST_LEN(ty->a) && r == 1; i++) {
            x = type_ccompat(LIST_AT(ty->a, i), blocker);
            if (x != 1)
                r = x;
        }
        for (i = 0; i < LIST_LEN(ty->b) && r == 1; i++) {
            x = type_ccompat(LIST_AT(ty->b, i), blocker);
            if (x != 1)
                r = x;
        }
        return r;
    default:
        return 0;
    }
}

/* ---- printing ---- */

static void print_list(U32 l, int variadic, Buf *out)
{
    U32 i, n = LIST_LEN(l);
    for (i = 0; i < n; i++) {
        if (i)
            buf_puts(out, ", ");
        if (variadic && i + 1 == n)
            buf_puts(out, "..");
        type_print(LIST_AT(l, i), out);
    }
}

void type_print(U32 t, Buf *out)
{
    Type *ty = TYPE(t);
    char num[32];
    switch (ty->kind) {
    case TY_INVALID: buf_puts(out, "<invalid>"); return;
    case TY_VOID: buf_puts(out, "<no value>"); return;
    case TY_BOOL: buf_puts(out, "bool"); return;
    case TY_INT:
        buf_putc(out, (ty->flags & TFL_SIGNED) ? 'i' : 'u');
        buf_putul(out, (unsigned long)ty->bits);
        return;
    case TY_FLOAT:
        buf_putc(out, 'f');
        buf_putul(out, (unsigned long)ty->bits);
        return;
    case TY_RUNE: buf_puts(out, "rune"); return;
    case TY_STRING: buf_puts(out, "string"); return;
    case TY_ERROR: buf_puts(out, "Error"); return;
    case TY_ANY: buf_puts(out, "any"); return;
    case TY_RAWPTR: buf_puts(out, "rawptr"); return;
    case TY_TYPE: buf_puts(out, "type"); return;
    case TY_PTR: buf_putc(out, '*'); type_print(ty->a, out); return;
    case TY_SLICE: buf_puts(out, "[]"); type_print(ty->a, out); return;
    case TY_OPT: buf_putc(out, '?'); type_print(ty->a, out); return;
    case TY_ARRAY:
        u64_to_dec(ty->len, num);
        buf_putc(out, '[');
        buf_puts(out, num);
        buf_putc(out, ']');
        type_print(ty->a, out);
        return;
    case TY_FN: {
        U32 nr = LIST_LEN(ty->b);
        if (ty->flags & TFL_UNSAFE)
            buf_puts(out, "unsafe ");
        buf_puts(out, "fn(");
        print_list(ty->a, (ty->flags & TFL_VARIADIC) != 0, out);
        buf_putc(out, ')');
        if (nr == 1) {
            buf_puts(out, " -> ");
            type_print(LIST_AT(ty->b, 0), out);
        } else if (nr > 1) {
            buf_puts(out, " -> (");
            print_list(ty->b, 0, out);
            buf_putc(out, ')');
        }
        if (ty->c) {
            /* err.detail.form: the last result written Error(D) */
            out->n -= nr > 1 ? 6 : 5;
            buf_puts(out, "Error(");
            type_print(ty->c, out);
            buf_putc(out, ')');
            if (nr > 1)
                buf_putc(out, ')');
        }
        return;
    }
    case TY_TUPLE:
        buf_putc(out, '(');
        print_list(ty->a, 0, out);
        buf_putc(out, ')');
        return;
    default:
        if (t == TID_TYPEKIND) {
            buf_puts(out, "TypeKind");
            return;
        }
        if (type_name_hook) {
            type_name_hook(t, out);
            return;
        }
        buf_puts(out, "<nominal>");
    }
}

const char *type_str(U32 t)
{
    static Buf bufs[4];
    static int next;
    Buf *b = &bufs[next];
    next = (next + 1) & 3;
    b->n = 0;
    type_print(t, b);
    buf_putc(b, 0);
    return b->p;
}
