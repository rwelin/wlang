/* lower.c - lowering of the checked AST to IR (docs/ir.md 5).
 *
 * One function at a time, in one walk over its body: expressions become
 * register code, places become reference arithmetic with explicit checks,
 * defers are copied onto every exit path, contracts become a prologue and
 * an epilogue.  Instructions are first collected per block in a builder
 * (linked lists), then copied block-contiguously into irm.ins with
 * unreachable blocks and NOPs dropped.  Nothing here allocates per node:
 * the builder arrays are reused across functions.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ir.h"
#include "check.h"
#include "parser.h"
#include "diag.h"
#include "interp.h"

U32 ir_new_func(U32 func, U32 type, const char *name, U32 nlen);
U32 ir_val_blob(U32 t, U32 v);

#define BOXBIT 0x80000000UL
#define MAXSTEPS 4

typedef struct LBlock {
    U32 head, tail;
    U8 term;
} LBlock;

typedef struct LLoop {
    U32 node, brk, cont, scope;
} LLoop;

typedef struct LStep {
    U32 pre_off;    /* offset of the array inside the current object */
    U32 atype;      /* array type (for pre_off) */
    U32 idx;        /* index register */
    U32 len;        /* constant length, or U32_MAX: from the base slice */
    U32 elem;       /* element type */
    U32 site;       /* bounds site */
} LStep;

enum { PL_REG, PL_MEM };

typedef struct Place {
    int kind;
    U32 reg;        /* PL_REG: variable register; PL_MEM: base reference */
    U32 off;
    U32 type;
    int nogen;      /* PL_MEM: frame-local storage, no generation check */
    U32 site;       /* stale site */
    U32 nsteps;
    LStep st[MAXSTEPS];
} Place;

static struct {
    U32 irf, func, file;
    File *f;
    Node *nodes;
    U32 ftype;
    /* builder */
    IrIns *ins;
    U32 *next;
    U32 nins, capins, capnext;
    LBlock *blocks;
    U32 nblocks, capblocks;
    U32 cur;
    U32 *regt;
    U8 *regvar;
    U32 nregs, capregs, capregvar;
    /* symbols */
    U32 *symloc;
    U32 capsymloc;
    U32 *touched;
    U32 ntouched, captouched;
    U32 box;
    U32 frame_ins;      /* index of the FRAME_ENTER placeholder */
    /* scopes */
    U32 *defers;
    U32 ndefers, capdefers;
    U32 *scopes;
    U32 nscopes, capscopes;
    LLoop *loops;
    U32 nloops, caploops;
    /* results */
    U32 res[64];
    U32 nres;
    U32 epi;            /* epilogue block or U32_MAX */
    int has_ensures;
    U32 fnode;          /* N_FN / N_TEST */
    /* old() */
    U32 *oldn, *oldr;
    U32 nold, capold, capold2;
    /* scratch for lists */
    U32 *scr;
    U32 nscr, capscr;
    /* intrinsic recognition */
    U32 raw_mod, fmt_mod;
    U32 in_names[IN_COUNT];
    U32 blank;
    int ready;
    /* annotation set */
    U32 alo;
    U32 *at, *av, *ar;
    U8 *ak, *ac;
} L;

#define ND(n) (L.nodes[(n)])
/* annotations of the function being lowered (its annotation set) */
#define TY(n) (L.at[(n) - L.alo])
#define VALN(n) (L.av[(n) - L.alo])
#define KIND(n) (L.ak[(n) - L.alo])
#define REF(n) (L.ar[(n) - L.alo])
#define CONV(n) (L.ac[(n) - L.alo])
#define XL(i) (L.f->ast.extra[(i)])
#define LLEN(l) (L.f->ast.extra[(l)])
#define LAT(l, i) (L.f->ast.extra[(l) + 1 + (i)])
#define GROW(arr, cap, need, T) \
    do { if ((need) > (cap)) (arr) = (T *)grow_array((arr), &(cap), (need), sizeof(T)); } while (0)

static void lfatal(U32 n, const char *msg)
{
    diag_error(L.f, L.f->toks[ast_first_tok(&L.f->ast, n)].off, 0, "internal error in lowering: %s", msg);
    fatal("lowering failed");
}

/* ---- builder ---- */

static U32 newblock(void)
{
    GROW(L.blocks, L.capblocks, L.nblocks + 1, LBlock);
    L.blocks[L.nblocks].head = L.blocks[L.nblocks].tail = U32_MAX;
    L.blocks[L.nblocks].term = 0;
    return L.nblocks++;
}

static void setblock(U32 b)
{
    L.cur = b;
}

static int is_term(void)
{
    return L.blocks[L.cur].term;
}

static int op_is_term(int op)
{
    return op == IR_JMP || op == IR_BR || op == IR_SWITCH || op == IR_RET || op == IR_UNREACHABLE ||
           op == IR_TRAP;
}

static U32 emit(int op, U32 type, U32 dst, U32 a, U32 b, U32 c, U32 site)
{
    IrIns *in;
    LBlock *bl;
    U32 i;
    if (L.blocks[L.cur].term)
        setblock(newblock());   /* dead code: dropped by finish() */
    GROW(L.ins, L.capins, L.nins + 1, IrIns);
    GROW(L.next, L.capnext, L.nins + 1, U32);
    i = L.nins++;
    in = &L.ins[i];
    in->op = (U8)op;
    in->flags = 0;
    in->aux = 0;
    in->type = type;
    in->dst = dst;
    in->a = a;
    in->b = b;
    in->c = c;
    in->site = site;
    L.next[i] = U32_MAX;
    bl = &L.blocks[L.cur];
    if (bl->tail == U32_MAX)
        bl->head = i;
    else
        L.next[bl->tail] = i;
    bl->tail = i;
    if (op_is_term(op))
        bl->term = 1;
    return i;
}

static U32 newreg(U32 type)
{
    GROW(L.regt, L.capregs, L.nregs + 2, U32);
    GROW(L.regvar, L.capregvar, L.nregs + 2, U8);
    L.nregs++;
    L.regt[L.nregs] = type;
    L.regvar[L.nregs] = 0;
    return L.nregs;
}

static U32 mklist(const U32 *items, U32 n)
{
    U32 l;
    if (n == 0)
        return 0;
    GROW(irm.lists, irm.caplists, irm.nlists + n + 1, U32);
    l = irm.nlists;
    irm.lists[l] = n;
    memcpy(irm.lists + l + 1, items, n * sizeof(U32));
    irm.nlists += n + 1;
    return l;
}

static void scr_push(U32 v)
{
    GROW(L.scr, L.capscr, L.nscr + 1, U32);
    L.scr[L.nscr++] = v;
}

static U32 kidx(U64 v)
{
    GROW(irm.consts, irm.capconsts, irm.nconsts + 1, U64);
    irm.consts[irm.nconsts] = v;
    return irm.nconsts++;
}

/* Constants and frame references are materialised once per function, in
 * the prologue block 0 (which dominates every use), and cached by value.
 * Their registers are marked (regvar 3) so that they are never adopted as
 * variables or written. */
#define KC_SIZE 2048
static U32 kc_type[KC_SIZE], kc_hi[KC_SIZE], kc_lo[KC_SIZE], kc_reg[KC_SIZE], kc_stamp[KC_SIZE];
static U32 kc_serial, kc_count;

static U32 emit0(int op, U32 type, U32 dst, U32 a)
{
    U32 save = L.cur, i;
    L.cur = 0;
    i = emit(op, type, dst, a, 0, 0, 0);
    L.cur = save;
    return i;
}

static U32 *kc_slot(U32 type, U32 hi, U32 lo)
{
    U32 h = (type * 2654435761UL ^ hi * 40503UL ^ lo * 2246822519UL) & (KC_SIZE - 1);
    for (;;) {
        if (kc_stamp[h] != kc_serial) {
            if (kc_count >= KC_SIZE / 2)
                return 0;
            kc_stamp[h] = kc_serial;
            kc_type[h] = type;
            kc_hi[h] = hi;
            kc_lo[h] = lo;
            kc_reg[h] = 0;
            kc_count++;
            return &kc_reg[h];
        }
        if (kc_type[h] == type && kc_hi[h] == hi && kc_lo[h] == lo)
            return &kc_reg[h];
        h = (h + 1) & (KC_SIZE - 1);
    }
}

static U32 kconst(U32 type, U64 v)
{
    U32 *slot = kc_slot(type, (U32)v.hi, (U32)v.lo), r;
    if (slot && *slot)
        return *slot;
    r = newreg(type);
    L.regvar[r] = 3;
    emit0(IR_CONST, type, r, kidx(v));
    if (slot)
        *slot = r;
    return r;
}

/* reference to the frame's boxes at offset off, as type pt */
static U32 frameref(U32 pt, U32 off)
{
    U32 *slot = kc_slot(pt, 0xFFFFFFFFUL, off), r;
    if (slot && *slot)
        return *slot;
    r = newreg(pt);
    L.regvar[r] = 3;
    emit0(IR_FRAMEREF, pt, r, off);
    if (slot)
        *slot = r;
    return r;
}

static U32 kint(U32 type, unsigned long v)
{
    return kconst(type, u64_from_ul(v));
}

static U64 float_bits(double d)
{
    U8 b[8];
    U64 r;
    union { U32 x; U8 c[sizeof(U32)]; } u;
    int le, i;
    u.x = 1;
    le = u.c[0] == 1;
    memcpy(b, &d, 8);
    r.hi = r.lo = 0;
    for (i = 0; i < 8; i++) {
        unsigned long byte = b[le ? i : 7 - i];
        if (i < 4)
            r.lo |= byte << (8 * i);
        else
            r.hi |= byte << (8 * (i - 4));
    }
    return r;
}

static U32 mov(U32 type, U32 src)
{
    U32 r = newreg(type);
    emit(IR_MOV, type, r, src, 0, 0, 0);
    return r;
}

/* ---- sites ---- */

static U32 node_tok_off(U32 n)
{
    return L.f->toks[ast_first_tok(&L.f->ast, n)].off;
}

static U32 mksite(int kind, U32 off)
{
    IrSite *s;
    GROW(irm.sites, irm.capsites, irm.nsites + 1, IrSite);
    s = &irm.sites[irm.nsites];
    memset(s, 0, sizeof *s);
    s->kind = (U8)kind;
    s->file = L.file;
    s->off = off;
    s->func = L.irf;
    return irm.nsites++;
}

static U32 site_at(int kind, U32 n)
{
    return mksite(kind, node_tok_off(n));
}

static U32 site_op(int kind, U32 n, int op)
{
    U32 s = mksite(kind, node_tok_off(n));   /* trap.loc.rules: the first token of the expression */
    irm.sites[s].op = (U32)op;
    return s;
}

/* Source text of the expression starting at node n: up to the first ',',
 * ')', ']', '}', ';', '{', 'requires' or 'ensures' at nesting depth 0. */
void ir_expr_text(File *f, U32 n, const char **p, U32 *len)
{
    U32 t = ast_first_tok(&f->ast, n), last = t;
    int depth = 0;
    Token *toks = f->toks;
    for (;; t++) {
        int k = toks[t].kind;
        if (k == T_EOF)
            break;
        if (depth == 0 && (k == T_COMMA || k == T_RPAREN || k == T_RBRACK || k == T_RBRACE || k == T_SEMI ||
                           k == T_LBRACE || k == T_REQUIRES || k == T_ENSURES))
            break;
        if (k == T_LPAREN || k == T_LBRACK || k == T_LBRACE || k == T_DOTBRACE)
            depth++;
        else if (k == T_RPAREN || k == T_RBRACK || k == T_RBRACE)
            depth--;
        last = t;
    }
    *p = (const char *)f->src + toks[ast_first_tok(&f->ast, n)].off;
    *len = toks[last].off + toks[last].len - toks[ast_first_tok(&f->ast, n)].off;
}

static void cond_text(U32 s, U32 n)
{
    U32 t = ast_first_tok(&L.f->ast, n), last = t;
    int depth = 0;
    Token *toks = L.f->toks;
    for (;; t++) {
        int k = toks[t].kind;
        if (k == T_EOF)
            break;
        if (depth == 0 && (k == T_COMMA || k == T_RPAREN || k == T_RBRACK || k == T_RBRACE || k == T_SEMI ||
                           k == T_LBRACE || k == T_REQUIRES || k == T_ENSURES))
            break;
        if (k == T_LPAREN || k == T_LBRACK || k == T_LBRACE || k == T_DOTBRACE)
            depth++;
        else if (k == T_RPAREN || k == T_RBRACK || k == T_RBRACE)
            depth--;
        last = t;
    }
    {
        /* trap.report.condition: each line break and the indentation after
         * it become one space */
        U32 a = toks[ast_first_tok(&L.f->ast, n)].off, b = toks[last].off + toks[last].len, i, k = 0;
        const char *src = (const char *)L.f->src;
        char *t = (char *)xmalloc(b - a + 1);
        for (i = a; i < b; i++) {
            if (src[i] == '\r' && i + 1 < b && src[i + 1] == '\n')
                continue;
            if (src[i] == '\n') {
                while (i + 1 < b && (src[i + 1] == ' ' || src[i + 1] == '\t'))
                    i++;
                t[k++] = ' ';
            } else {
                t[k++] = src[i];
            }
        }
        irm.sites[s].cond = ir_data_str(t, k);
        irm.sites[s].cond_len = k;
        free(t);
    }
}

/* ---- type helpers ---- */

static U32 tsize(U32 t)
{
    return ir_size(t);
}

static U8 *hasarr;
static U32 nhasarr;

/* Does t contain an array by value (directly or in struct fields)? */
static int type_has_array(U32 t)
{
    U32 b = type_base(t), i;
    int r = 0;
    if (t < nhasarr && hasarr[t])
        return hasarr[t] == 1;
    if (TKIND(b) == TY_ARRAY) {
        r = 1;
    } else if (TKIND(b) == TY_STRUCT) {
        for (i = 0; i < TYPE(b)->b && !r; i++)
            r = type_has_array(tt.fields[TYPE(b)->a + i].type);
    }
    if (t >= nhasarr) {
        U32 old = nhasarr, nn = tt.n + 64;
        hasarr = (U8 *)xrealloc(hasarr, nn);
        memset(hasarr + old, 0, nn - old);
        nhasarr = nn;
    }
    hasarr[t] = (U8)(r ? 1 : 2);
    return r;
}

static U32 box_alloc(U32 t)
{
    U32 al = ir_align(t), off;
    L.box = (L.box + al - 1) / al * al;
    off = L.box;
    L.box += tsize(t);
    return off;
}

static U32 field_off(U32 st, U32 idx)
{
    return (U32)u64_to_ul(tt.fields[TYPE(type_base(st))->a + idx].val);
}

static U32 field_type(U32 st, U32 idx)
{
    return tt.fields[TYPE(type_base(st))->a + idx].type;
}

/* ---- symbols ---- */

static void symloc_set(U32 s, U32 v)
{
    if (s >= L.capsymloc) {
        U32 old = L.capsymloc;
        L.symloc = (U32 *)grow_array(L.symloc, &L.capsymloc, s + 1, sizeof(U32));
        memset(L.symloc + old, 0, (L.capsymloc - old) * sizeof(U32));
    }
    if (!L.symloc[s]) {
        GROW(L.touched, L.captouched, L.ntouched + 1, U32);
        L.touched[L.ntouched++] = s;
    }
    L.symloc[s] = v;
}

static U32 symloc_get(U32 s)
{
    return s < L.capsymloc ? L.symloc[s] : 0;
}

static int sym_in_memory(U32 s)
{
    Sym *sy = &prog.syms[s];
    return sy->kind == SK_VAR && ((sy->flags & SF_BOXED) || type_has_array(sy->type));
}

/* ---- forward declarations ---- */

static U32 lx(U32 n);
static U32 lxc(U32 n, U32 want);
static U32 lcall(U32 n, U32 *res, U32 maxres);
static void lplace(U32 n, Place *p);
static U32 pread(Place *p);
static void pwrite(Place *p, U32 v);
static U32 paddr(Place *p);
static void lbranch(U32 n, U32 bt, U32 bf);
static void lstmt(U32 n);
static void lstmts(U32 list);

static U32 strip(U32 n)
{
    while (ND(n).kind == N_PAREN)
        n = ND(n).a;
    return n;
}

/* ---- constants ---- */

static U32 lzero(U32 t)
{
    U32 r;
    if (ir_class(t) != RC_AGG)
        return kint(t, 0);
    r = newreg(t);
    emit(IR_ZERO, t, r, 0, 0, 0, 0);
    return r;
}

static U32 lpoison(U32 t)
{
    U32 r;
    if (ir_class(t) != RC_AGG && TKIND(type_base(t)) != TY_FN && (TYPE(type_base(t))->flags & TFL_ZEROABLE))
        return kint(t, 0);
    if (ir_class(t) != RC_AGG && TKIND(type_base(t)) == TY_ENUM)
        return kconst(t, tt.fields[TYPE(type_base(t))->a].val);
    r = newreg(t);
    emit(IR_BLOB, t, r, ir_poison_blob(t), 0, 0, 0);
    return r;
}

static U32 lconst(U32 t, U32 v)
{
    Val *x;
    U32 r;
    if (VAL_IS_TYPE(v))
        return kint(TID_TYPE, (unsigned long)VAL_TYPE_OF(v));
    x = VAL(v);
    switch (x->kind) {
    case VK_INT: case VK_BOOL:
        return kconst(t, x->u.i);
    case VK_FLOAT:
        return kconst(t, float_bits(x->u.f));
    case VK_ERROR:
        return kint(TID_ERROR, (unsigned long)error_id(x->u.r.a));
    case VK_STRING: {
        Str s = vt.strs[x->u.r.a];
        r = newreg(TID_STRING);
        emit(IR_STR, TID_STRING, r, ir_data_str(s.p, s.len), s.len, 0, 0);
        return r;
    }
    case VK_FN:
        r = newreg(t);
        emit(IR_FUNC, t, r, ir_func_of(x->u.r.a), 0, 0, 0);
        return r;
    case VK_FOREIGN:
        return lpoison(t);
    case VK_NULL: case VK_ZERO:
        return lzero(t);
    default:
        if (ir_class(t) != RC_AGG)
            return kint(t, 0);
        r = newreg(t);
        emit(IR_BLOB, t, r, ir_val_blob(t, v), 0, 0, 0);
        return r;
    }
}

/* ---- optionals ---- */

static U32 opt_of(U32 t)
{
    return type_opt(t);
}

static U32 wrap(U32 r, U32 t)
{
    U32 ot = opt_of(t), o;
    if (ir_opt_niche(ot)) {
        o = newreg(ot);
        emit(IR_MOV, ot, o, r, 0, 0, 0);
        return o;
    }
    o = lzero(ot);
    emit(IR_INSERT, t, o, r, 0, 0, 0);
    emit(IR_INSERT, TID_BOOL, o, kint(TID_BOOL, 1), tsize(t), 0, 0);
    return o;
}

static U32 is_some(U32 o, U32 ot)
{
    int niche = ir_opt_niche(ot);
    U32 r = newreg(TID_BOOL), x;
    if (niche == 1) {
        x = newreg(TID_U64);
        emit(IR_EXTRACT, TID_U64, x, o, REF_ADDR, 0, 0);
        emit(IR_NE, TID_U64, r, x, kint(TID_U64, 0), 0, 0);
    } else if (niche == 2) {
        x = newreg(TID_U64);
        emit(IR_EXTRACT, TID_U64, x, o, REF_LEN, 0, 0);
        emit(IR_NE, TID_U64, r, x, kconst(TID_U64, U64_MAX), 0, 0);
    } else {
        emit(IR_EXTRACT, TID_BOOL, r, o, tsize(TYPE(ot)->a), 0, 0);
    }
    return r;
}

static U32 payload(U32 o, U32 ot)
{
    U32 t = TYPE(ot)->a, r = newreg(t);
    if (ir_opt_niche(ot))
        emit(IR_MOV, t, r, o, 0, 0, 0);
    else
        emit(IR_EXTRACT, t, r, o, 0, 0, 0);
    return r;
}

/* ---- conversions at use sites ---- */

static U32 box_any(U32 v, U32 t)
{
    U32 off = box_alloc(t), ref = frameref(type_ptr(t), off), r = newreg(TID_ANY);
    emit(IR_STORE, t, 0, ref, 0, v, 0);
    emit(IR_MKANY, TID_ANY, r, ref, IR_TID(t), 0, 0);
    return r;
}

static U32 lxc(U32 n, U32 want)
{
    U32 r, t;
    (void)want;
    if (CONV(n) == CONV_POISON)
        return lpoison(TY(n));
    r = lx(n);
    t = TY(n);
    switch (CONV(n)) {
    case CONV_WRAP:
        return wrap(r, t);
    case CONV_ANY:
        return box_any(r, t);
    default:
        return r;
    }
}

/* A value that stays valid while the variables it came from change. */
static U32 lx_copy(U32 n)
{
    U32 r = lx(n);
    if (L.regvar[r] == 1)
        r = mov(L.regt[r], r);
    return r;
}

/* ---- variables ---- */

/* Storage for a new local variable initialised with register v. */
static void declare_var(U32 s, U32 v)
{
    Sym *sy = &prog.syms[s];
    if (sym_in_memory(s)) {
        U32 loc = symloc_get(s), off, ref;
        if (loc & BOXBIT) {
            off = (U32)(loc & ~BOXBIT);
        } else {
            off = box_alloc(sy->type);
            symloc_set(s, (U32)(off | BOXBIT));
        }
        ref = frameref(type_ptr(sy->type), off);
        emit(IR_STORE, sy->type, 0, ref, 0, v, 0);
        return;
    }
    if (!L.regvar[v] && L.regt[v] == sy->type) {
        /* adopt a fresh temporary as the variable's register */
        L.regvar[v] = 1;
        symloc_set(s, v);
        return;
    }
    {
        U32 r = symloc_get(s);
        if (!r || (r & BOXBIT)) {
            r = newreg(sy->type);
            L.regvar[r] = 1;
            symloc_set(s, r);
        }
        emit(IR_MOV, sy->type, r, v, 0, 0, 0);
    }
}

/* Immutable names (parameters, bindings): never adopted, never copied. */
static void bind(U32 s, U32 r)
{
    if (!L.regvar[r])
        L.regvar[r] = 2;
    symloc_set(s, r);
}

static U32 result_index(U32 s)
{
    U32 results = ND(L.fnode).b, j, node = prog.syms[s].node;
    for (j = 0; j < LLEN(results); j++)
        if (LAT(results, j) == node)
            return j;
    lfatal(L.fnode, "unknown result name");
    return 0;
}

static U32 lident(U32 n)
{
    U32 s = REF(n), loc;
    Sym *sy;
    if (!s)
        lfatal(n, "unresolved identifier");
    sy = &prog.syms[s];
    if (sy->kind == SK_RESULT)
        return L.res[result_index(s)];
    loc = symloc_get(s);
    if (!loc)
        lfatal(n, "variable without storage");
    if (loc & BOXBIT) {
        U32 ref = frameref(type_ptr(sy->type), (U32)(loc & ~BOXBIT)), r = newreg(sy->type);
        emit(IR_LOAD, sy->type, r, ref, 0, 0, 0);
        return r;
    }
    return loc;
}

/* ---- places ---- */

static int is_place(U32 n)
{
    n = strip(n);
    switch (ND(n).kind) {
    case N_IDENT:
        return REF(n) && prog.syms[REF(n)].kind == SK_VAR;
    case N_DEREF:
        return 1;
    case N_SELECT:
        if (KIND(n) == RK_FIELD)
            return is_place(ND(n).a);
        return KIND(n) == RK_FIELD_DEREF;
    case N_INDEX:
        if (KIND(n) == RK_INDEX_ARRAY)
            return is_place(ND(n).a);
        return KIND(n) == RK_INDEX_SLICE || KIND(n) == RK_INDEX_PTR_ARRAY;
    default:
        return 0;
    }
}

static void resolve(Place *p)
{
    U32 ref = p->reg, i;
    for (i = 0; i < p->nsteps; i++) {
        LStep *s = &p->st[i];
        U32 len, nref;
        if (s->len == U32_MAX) {
            len = newreg(TID_I64);
            emit(IR_EXTRACT, TID_I64, len, ref, REF_LEN, 0, 0);
        } else {
            len = kint(TID_I64, (unsigned long)s->len);
        }
        if (s->pre_off) {
            nref = newreg(type_ptr(s->atype));
            emit(IR_REFOFF, type_ptr(s->atype), nref, ref, s->pre_off, 0, 0);
            ref = nref;
        }
        emit(IR_CHKBOUNDS, 0, 0, s->idx, len, 0, s->site);
        nref = newreg(type_ptr(s->elem));
        emit(IR_REFIDX, type_ptr(s->elem), nref, ref, s->idx, 0, 0);
        ref = nref;
    }
    p->reg = ref;
    p->nsteps = 0;
}

static void push_step(Place *p, U32 atype, U32 idx, U32 len, U32 elem, U32 site)
{
    LStep *s;
    if (p->nsteps == MAXSTEPS)
        resolve(p);
    s = &p->st[p->nsteps++];
    s->pre_off = p->off;
    s->atype = atype;
    s->idx = idx;
    s->len = len;
    s->elem = elem;
    s->site = site;
    p->off = 0;
}

/* stmt.assign.order: in a multiple assignment every place's operands are
   evaluated before any store, so the registers they read are snapshots */
static int place_copy;
#define LXP(x) (place_copy ? lx_copy(x) : lx(x))

static void lplace(U32 n, Place *p)
{
    n = strip(n);
    switch (ND(n).kind) {
    case N_IDENT: {
        U32 s = REF(n), loc = symloc_get(s);
        Sym *sy = &prog.syms[s];
        if (!loc)
            lfatal(n, "variable without storage");
        p->off = 0;
        p->type = sy->type;
        p->nsteps = 0;
        p->site = 0;
        if (loc & BOXBIT) {
            p->kind = PL_MEM;
            p->reg = frameref(type_ptr(sy->type), (U32)(loc & ~BOXBIT));
            p->nogen = 1;
        } else {
            p->kind = PL_REG;
            p->reg = loc;
            p->nogen = 1;
        }
        return;
    }
    case N_DEREF:
        p->kind = PL_MEM;
        p->reg = LXP(ND(n).a);
        p->off = 0;
        p->type = TY(n);
        p->nogen = 0;
        p->nsteps = 0;
        p->site = site_at(SITE_STALE, n);
        return;
    case N_SELECT: {
        U32 st;
        if (KIND(n) == RK_FIELD) {
            lplace(ND(n).a, p);
            st = p->type;
        } else if (KIND(n) == RK_FIELD_DEREF) {
            p->kind = PL_MEM;
            p->reg = LXP(ND(n).a);
            p->off = 0;
            p->nogen = 0;
            p->nsteps = 0;
            p->site = site_at(SITE_STALE, n);
            st = TYPE(type_base(TY(ND(n).a)))->a;
        } else {
            lfatal(n, "selection is not a place");
            return;
        }
        p->off += field_off(st, REF(n));
        p->type = field_type(st, REF(n));
        return;
    }
    case N_INDEX: {
        U32 at, idx, b;
        if (KIND(n) == RK_INDEX_ARRAY) {
            lplace(ND(n).a, p);
            if (p->kind != PL_MEM)
                lfatal(n, "array place in a register");
            at = type_base(p->type);
        } else if (KIND(n) == RK_INDEX_PTR_ARRAY) {
            p->kind = PL_MEM;
            p->reg = LXP(ND(n).a);
            p->off = 0;
            p->nogen = 0;
            p->nsteps = 0;
            p->site = site_at(SITE_STALE, n);
            at = type_base(TYPE(type_base(TY(ND(n).a)))->a);
        } else if (KIND(n) == RK_INDEX_SLICE) {
            p->kind = PL_MEM;
            p->reg = LXP(ND(n).a);
            p->off = 0;
            p->nogen = 0;
            p->nsteps = 0;
            p->site = site_at(SITE_STALE, n);
            at = type_base(TY(ND(n).a));
        } else {
            lfatal(n, "index is not a place");
            return;
        }
        idx = LXP(ND(n).b);
        b = TKIND(at) == TY_SLICE ? U32_MAX : (U32)u64_to_ul(TYPE(at)->len);
        if (!p->site)
            p->site = site_at(SITE_STALE, n);
        push_step(p, at, idx, b, TYPE(at)->a, site_at(SITE_BOUNDS, n));
        p->type = TYPE(at)->a;
        return;
    }
    default:
        lfatal(n, "not a place");
    }
}

static U32 pread(Place *p)
{
    U32 r;
    if (p->kind == PL_REG) {
        if (p->off == 0 && L.regt[p->reg] == p->type)
            return p->reg;
        r = newreg(p->type);
        emit(IR_EXTRACT, p->type, r, p->reg, p->off, 0, 0);
        return r;
    }
    resolve(p);
    if (!p->nogen)
        emit(IR_CHKGEN, 0, 0, p->reg, 0, 0, p->site);
    r = newreg(p->type);
    emit(IR_LOAD, p->type, r, p->reg, p->off, 0, 0);
    return r;
}

static void pwrite(Place *p, U32 v)
{
    if (p->kind == PL_REG) {
        if (p->off == 0 && L.regt[p->reg] == p->type)
            emit(IR_MOV, p->type, p->reg, v, 0, 0, 0);
        else
            emit(IR_INSERT, p->type, p->reg, v, p->off, 0, 0);
        return;
    }
    resolve(p);
    if (!p->nogen)
        emit(IR_CHKGEN, 0, 0, p->reg, 0, 0, p->site);
    emit(IR_STORE, p->type, 0, p->reg, p->off, v, 0);
}

static U32 paddr(Place *p)
{
    U32 r;
    if (p->kind != PL_MEM)
        lfatal(L.fnode, "address of a register");
    resolve(p);
    if (!p->off && L.regt[p->reg] == type_ptr(p->type))
        return p->reg;
    r = newreg(type_ptr(p->type));
    emit(IR_REFOFF, type_ptr(p->type), r, p->reg, p->off, 0, 0);
    return r;
}

/* ---- operators ---- */

static int arith_op(int tok)
{
    switch (tok) {
    case T_PLUS: return IR_ADD;
    case T_MINUS: return IR_SUB;
    case T_STAR: return IR_MUL;
    case T_SLASH: return IR_DIV;
    case T_PERCENT: return IR_REM;
    case T_PLUSPCT: return IR_ADDW;
    case T_MINUSPCT: return IR_SUBW;
    case T_STARPCT: return IR_MULW;
    case T_AMP: return IR_AND;
    case T_PIPE: return IR_OR;
    case T_CARET: return IR_XOR;
    case T_SHL: return IR_SHL;
    case T_SHR: return IR_SHR;
    default: return 0;
    }
}

static U32 arith(int tok, U32 t, U32 a, U32 b, U32 node)
{
    int op = arith_op(tok);
    U32 r = newreg(t), site = 0;
    if (ir_class(t) == RC_INT) {
        if (op == IR_ADD || op == IR_SUB || op == IR_MUL)
            site = site_op(SITE_OVERFLOW, node, tok);
        else if (op == IR_DIV || op == IR_REM)
            site = site_op(SITE_DIVISION, node, tok);
        else if (op == IR_SHL || op == IR_SHR)
            site = site_op(SITE_SHIFT, node, tok);
    }
    emit(op, t, r, a, b, 0, site);
    return r;
}

static int cmp_op(int tok)
{
    switch (tok) {
    case T_EQ: return IR_EQ;
    case T_NE: return IR_NE;
    case T_LT: return IR_LT;
    case T_LE: return IR_LE;
    case T_GT: return IR_GT;
    default: return IR_GE;
    }
}

static U32 lcompare(U32 n)
{
    U32 a = ND(n).a, b = ND(n).b, t = TY(a), r;
    int op = ND(n).op;
    if (TKIND(t) == TY_OPT) {
        U32 x = ND(strip(a)).kind == N_NONE ? b : a, s = is_some(lx(x), t);
        if (op == T_NE)
            return s;
        r = newreg(TID_BOOL);
        emit(IR_LNOT, TID_BOOL, r, s, 0, 0, 0);
        return r;
    }
    {
        U32 ra = lx(a), rb = lx(b), site = 0;
        if (TKIND(type_base(t)) == TY_STRING)
            site = site_op(SITE_STALE, n, op);
        r = newreg(TID_BOOL);
        emit(cmp_op(op), t, r, ra, rb, 0, site);
        return r;
    }
}

int ir_lower_nofold;

/* With ir_lower_nofold (w eval-consts), constant operators are computed by
 * the IR instead of being taken from the checker's folded value. */
static int refold(U32 n)
{
    switch (ND(n).kind) {
    case N_UNARY:   /* -32768: the literal alone has no value of the type */
        return VALN(ND(n).a) != 0;
    case N_BINARY: case N_PAREN: case N_INDEX: case N_LITERAL:
        return 1;
    case N_SELECT:
        return KIND(n) == RK_FIELD;
    case N_CALL:
        if (KIND(n) != RK_CALL_BUILTIN)
            return 0;
        switch (REF(n)) {
        case BI_CAST: case BI_TRUNCATE: case BI_BITCAST: case BI_MIN: case BI_MAX: case BI_ABS: case BI_LEN:
            return 1;
        default:
            return 0;
        }
    default:
        return 0;
    }
}

static U32 lbool_via_branch(U32 n)
{
    U32 r = newreg(TID_BOOL), bt = newblock(), bf = newblock(), bd = newblock();
    lbranch(n, bt, bf);
    setblock(bt);
    emit(IR_CONST, TID_BOOL, r, kidx(U64_ONE), 0, 0, 0);
    emit(IR_JMP, 0, 0, bd, 0, 0, 0);
    setblock(bf);
    emit(IR_CONST, TID_BOOL, r, kidx(U64_ZERO), 0, 0, 0);
    emit(IR_JMP, 0, 0, bd, 0, 0, 0);
    setblock(bd);
    return r;
}

static void lbranch(U32 n, U32 bt, U32 bf)
{
    U32 v;
    n = strip(n);
    v = VALN(n);
    if (v && !VAL_IS_TYPE(v) && VAL(v)->kind == VK_BOOL && !(ir_lower_nofold && refold(n))) {
        emit(IR_JMP, 0, 0, u64_is_zero(VAL(v)->u.i) ? bf : bt, 0, 0, 0);
        return;
    }
    if (ND(n).kind == N_BINARY && (ND(n).op == T_ANDAND || ND(n).op == T_OROR)) {
        U32 mid = newblock();
        if (ND(n).op == T_ANDAND)
            lbranch(ND(n).a, mid, bf);
        else
            lbranch(ND(n).a, bt, mid);
        setblock(mid);
        lbranch(ND(n).b, bt, bf);
        return;
    }
    if (ND(n).kind == N_UNARY && ND(n).op == T_BANG) {
        lbranch(ND(n).a, bf, bt);
        return;
    }
    emit(IR_BR, 0, 0, lx(n), bt, bf, 0);
}

/* ---- selection, indexing, slicing ---- */

static U32 lselect(U32 n)
{
    U32 a = ND(n).a;
    switch (KIND(n)) {
    case RK_FIELD: case RK_FIELD_DEREF: {
        Place p;
        U32 v, r;
        if (KIND(n) == RK_FIELD_DEREF || is_place(a)) {
            lplace(n, &p);
            return pread(&p);
        }
        v = lx(a);
        r = newreg(TY(n));
        emit(IR_EXTRACT, TY(n), r, v, field_off(TY(a), REF(n)), 0, 0);
        return r;
    }
    case RK_PAYLOAD: case RK_PAYLOAD_DEREF: {
        U32 u, ut, tag, eq, ot = TY(n), pt = TYPE(ot)->a, res, yes, done, pv, tagt;
        if (KIND(n) == RK_PAYLOAD_DEREF) {
            U32 p = lx(a);
            ut = TYPE(type_base(TY(a)))->a;
            emit(IR_CHKGEN, 0, 0, p, 0, 0, site_at(SITE_STALE, n));
            u = newreg(ut);
            emit(IR_LOAD, ut, u, p, 0, 0, 0);
        } else {
            u = lx(a);
            ut = TY(a);
        }
        tagt = TYPE(type_base(ut))->c;
        tag = newreg(tagt);
        emit(IR_EXTRACT, tagt, tag, u, 0, 0, 0);
        eq = newreg(TID_BOOL);
        emit(IR_EQ, tagt, eq, tag, kint(tagt, (unsigned long)REF(n)), 0, 0);
        res = lzero(ot);
        yes = newblock();
        done = newblock();
        emit(IR_BR, 0, 0, eq, yes, done, 0);
        setblock(yes);
        pv = newreg(pt);
        emit(IR_EXTRACT, pt, pv, u, ir_union_payload_off(ut), 0, 0);
        emit(IR_MOV, ot, res, wrap(pv, pt), 0, 0, 0);
        emit(IR_JMP, 0, 0, done, 0, 0, 0);
        setblock(done);
        return res;
    }
    default:
        lfatal(n, "unexpected selection");
        return 0;
    }
}

static U32 lindex(U32 n)
{
    U32 a = ND(n).a;
    if (KIND(n) == RK_INDEX_STRING) {
        U32 s = lx(a), i = lx(ND(n).b), len = newreg(TID_I64), ref = newreg(type_ptr(TID_U8)), r = newreg(TID_U8);
        emit(IR_EXTRACT, TID_I64, len, s, REF_LEN, 0, 0);
        emit(IR_CHKBOUNDS, 0, 0, i, len, 0, site_at(SITE_BOUNDS, n));
        emit(IR_CHKGEN, 0, 0, s, 0, 0, site_at(SITE_STALE, n));
        emit(IR_REFIDX, type_ptr(TID_U8), ref, s, i, 0, 0);
        emit(IR_LOAD, TID_U8, r, ref, 0, 0, 0);
        return r;
    }
    if (KIND(n) == RK_INDEX_ARRAY && !is_place(a)) {
        U32 v = lx(a), i = lx(ND(n).b), at = type_base(TY(a)), r = newreg(TY(n));
        emit(IR_CHKBOUNDS, 0, 0, i, kint(TID_I64, (unsigned long)u64_to_ul(TYPE(at)->len)), 0, site_at(SITE_BOUNDS, n));
        emit(IR_EXTRACTI, TY(n), r, v, i, 0, 0);
        return r;
    }
    {
        Place p;
        lplace(n, &p);
        return pread(&p);
    }
}

static U32 lslice(U32 n)
{
    U32 a = ND(n).a, base, len, lo, hi, rt = TY(n), r;
    int nogen = 0, is_str = 0;
    (void)nogen;
    switch (KIND(n)) {
    case RK_INDEX_SLICE: case RK_INDEX_STRING:
        is_str = KIND(n) == RK_INDEX_STRING;
        base = lx(a);
        len = newreg(TID_I64);
        emit(IR_EXTRACT, TID_I64, len, base, REF_LEN, 0, 0);
        break;
    case RK_INDEX_ARRAY: {
        Place p;
        lplace(a, &p);
        base = paddr(&p);
        len = kint(TID_I64, (unsigned long)u64_to_ul(TYPE(type_base(TY(a)))->len));
        break;
    }
    default: /* RK_INDEX_PTR_ARRAY */
        base = lx(a);
        len = kint(TID_I64, (unsigned long)u64_to_ul(TYPE(type_base(TYPE(type_base(TY(a)))->a))->len));
        break;
    }
    lo = ND(n).b ? lx(ND(n).b) : kint(TID_I64, 0);
    hi = ND(n).c ? lx(ND(n).c) : len;
    emit(IR_CHKSLICE, 0, 0, lo, hi, len, site_at(SITE_BOUNDS, n));
    if (is_str) {
        U32 s = site_at(SITE_STRB, n);
        if (ND(n).b)
            emit(IR_CHKSTRB, 0, 0, base, lo, 0, s);
        if (ND(n).c)
            emit(IR_CHKSTRB, 0, 0, base, hi, 0, s);
    }
    r = newreg(rt);
    emit(IR_SUBSLICE, rt, r, base, lo, hi, 0);
    return r;
}

/* ---- literals ---- */

static U32 lliteral(U32 n)
{
    U32 t = TY(n), b = type_base(t), elems = ND(n).b, i, r = lzero(t);
    if (TKIND(b) == TY_STRUCT) {
        for (i = 0; i < LLEN(elems); i++) {
            U32 e = LAT(elems, i), f = U32_MAX, k, name = L.f->toks[ND(e).a].aux, v;
            for (k = 0; k < TYPE(b)->b; k++)
                if (tt.fields[TYPE(b)->a + k].name == name)
                    f = k;
            if (f == U32_MAX)
                lfatal(e, "unknown field");
            v = lxc(ND(e).b, field_type(b, f));
            emit(IR_INSERT, field_type(b, f), r, v, field_off(b, f), 0, 0);
        }
    } else {
        U32 et = TYPE(b)->a, es = tsize(et);
        for (i = 0; i < LLEN(elems); i++) {
            U32 v = lxc(LAT(elems, i), et);
            emit(IR_INSERT, et, r, v, i * es, 0, 0);
        }
    }
    return r;
}

/* ---- calls ---- */

static U32 lbuiltin(U32 n, U32 *res);

static U32 call_results(U32 ft, U32 *res)
{
    U32 rl = TYPE(ft)->b, i, nr = LIST_LEN(rl);
    for (i = 0; i < nr; i++)
        res[i] = newreg(LIST_AT(rl, i));
    return nr;
}

/* The runtime arguments of call n: all of them, except for a call of an
 * instantiation, whose compile-time ($) arguments are not passed.  They
 * are pushed on rst (a stack: nested calls push above); returns the
 * start. */
static U32 *rst;
static U32 nrst, caprst;

static U32 runtime_args(U32 n, U32 *count)
{
    U32 args = ND(n).b, nargs = LLEN(args), i, start = nrst;
    Func *fu;
    File *gf;
    U32 gparams, gnp;
    if (nrst + nargs > caprst)
        rst = (U32 *)grow_array(rst, &caprst, nrst + nargs, sizeof(U32));
    if (KIND(n) != RK_CALL_DIRECT || !(prog.funcs[REF(n)].flags & FN_F_INST)) {
        for (i = 0; i < nargs; i++)
            rst[nrst++] = LAT(args, i);
        *count = nargs;
        return start;
    }
    fu = &prog.funcs[REF(n)];
    gf = prog.files[fu->file];
    gparams = gf->ast.nodes[fu->node].a;
    gnp = gf->ast.extra[gparams];
    for (i = 0; i < nargs; i++) {
        U32 p = gf->ast.extra[gparams + 1 + (i < gnp ? i : gnp - 1)];
        if (!(gf->ast.nodes[p].flags & PARAM_POLY))
            rst[nrst++] = LAT(args, i);
    }
    *count = nrst - start;
    return start;
}

#define ARG(i) (rst[a0 + (i)])

/* Lowers the arguments of a call of a function of type ft into L.scr
 * (from mark on). */
static void call_args(U32 n, U32 ft)
{
    U32 nargs, pl = TYPE(ft)->a, np = LIST_LEN(pl), i, a0;
    int variadic = (TYPE(ft)->flags & TFL_VARIADIC) != 0;
    U32 nfixed = variadic ? np - 1 : np;
    a0 = runtime_args(n, &nargs);
    for (i = 0; i < nargs && i < nfixed; i++)
        scr_push(lxc(ARG(i), LIST_AT(pl, i)));
    if (variadic) {
        U32 et = LIST_AT(pl, np - 1), st = type_slice(et), k = nargs - nfixed;
        if (k == 1 && ND(ARG(nfixed)).kind == N_SPREAD) {
            scr_push(lx(ND(ARG(nfixed)).a));
        } else if (k == 0) {
            scr_push(lzero(st));
        } else {
            U32 at = type_array(et, u64_from_ul((unsigned long)k)), off = box_alloc(at), es = tsize(et);
            U32 ref = frameref(type_ptr(at), off), s = newreg(st);
            for (i = 0; i < k; i++) {
                U32 v = lxc(ARG(nfixed + i), et);
                emit(IR_STORE, et, 0, ref, i * es, v, 0);
            }
            emit(IR_SUBSLICE, st, s, ref, kint(TID_I64, 0), kint(TID_I64, (unsigned long)k), 0);
            scr_push(s);
        }
    }
    nrst = a0;
}

/* spec 10.5: the detail type of an error function type (NoDetail for a
 * plain Error) and whether its invocations have a detail slot (size > 0). */
static U32 ldetail(U32 ft)
{
    ft = type_base(ft);
    return TYPE(ft)->c ? TYPE(ft)->c : prog.tid_nodetail;
}

static int has_slot(U32 ft)
{
    ft = type_base(ft);
    return TYPE(ft)->c && tsize(TYPE(ft)->c) > 0;
}

/* Lowers call n into res[]; returns the number of values.  mode LC_DETAIL
 * also receives the detail result (err.detail.bind) as one more value;
 * LC_FORWARD passes this invocation's detail slot on (err.detail.forward;
 * the detail types are identical). */
enum { LC_PLAIN, LC_DETAIL, LC_FORWARD };

static U32 lcall(U32 n, U32 *res, U32 mode)
{
    U32 callee = strip(ND(n).a), ft, mark = L.nscr, nr, al, cv = 0, func = 0, rl, ci;
    int kind = KIND(n), intr = 0, flags = 0;
    switch (kind) {
    case RK_CALL_BUILTIN:
        return lbuiltin(n, res);
    case RK_CALL_VARIANT: {
        U32 ut = TY(n), vi = REF(n), pt = field_type(ut, vi), r = lzero(ut), tagt = TYPE(type_base(ut))->c, v;
        emit(IR_INSERT, tagt, r, kint(tagt, (unsigned long)vi), 0, 0, 0);
        v = lxc(LAT(ND(n).b, 0), pt);
        emit(IR_INSERT, pt, r, v, ir_union_payload_off(ut), 0, 0);
        res[0] = r;
        return 1;
    }
    case RK_CALL_RAW: {
        U32 args = ND(n).b, i, t = 0, first = 0;
        const char *name = intern_str(&prog.ctx.names, prog.syms[REF(n)].name).p;
        intr = ir_intrin_of_sym(REF(n));
        if (!strcmp(name, "load") || !strcmp(name, "make_ptr") || !strcmp(name, "make_slice")) {
            t = VAL_TYPE_OF(VALN(LAT(args, 0)));
            first = 1;
        } else if (!strcmp(name, "store")) {
            t = TY(LAT(args, 1));
        } else {
            t = TYPE(TY(LAT(args, 0)))->a;
        }
        for (i = first; i < LLEN(args); i++)
            scr_push(lx(LAT(args, i)));
        nr = TY(n) == TID_VOID ? 0 : 1;
        if (nr)
            res[0] = newreg(TY(n));
        al = mklist(L.scr + mark, L.nscr - mark);
        L.nscr = mark;
        emit(IR_INTRIN, t, mklist(res, nr), (U32)intr, al, 0, site_at(SITE_STALE, n));
        return nr;
    }
    case RK_CALL_DIRECT:
        func = REF(n);
        ft = prog.funcs[func].type;
        intr = ir_intrin_of_func(func);
        break;
    case RK_CALL_FOREIGN:
        ft = TY(callee);
        break;
    default:
        cv = lx(callee);
        ft = type_base(TY(callee));
        break;
    }
    call_args(n, ft);
    nr = call_results(ft, res);
    al = mklist(L.scr + mark, L.nscr - mark);
    L.nscr = mark;
    if (mode == LC_DETAIL && has_slot(ft)) {
        res[nr] = newreg(ldetail(ft));
        flags = IRI_DETAIL;
        rl = mklist(res, nr + 1);
    } else {
        rl = mklist(res, nr);
        if (mode == LC_FORWARD && has_slot(ft) && has_slot(L.ftype))
            flags = IRI_DFWD;
    }
    if (intr) {
        emit(IR_INTRIN, 0, rl, (U32)intr, al, 0, site_at(SITE_STALE, n));
    } else if (kind == RK_CALL_DIRECT) {
        ci = emit(IR_CALL, 0, rl, ir_func_of(func), al, 0, site_at(SITE_CALL, n));
        L.ins[ci].flags = (U8)flags;
    } else if (kind == RK_CALL_FOREIGN) {
        Val *x = VAL(prog.syms[REF(n)].val);
        Str s = vt.strs[x->u.r.a];
        emit(IR_CALLF, 0, rl, ir_data_str(s.p, s.len), al, s.len, site_at(SITE_CALL, n));
    } else {
        ci = emit(IR_CALLI, 0, rl, cv, al, 0, site_at(SITE_CALL, n));
        L.ins[ci].flags = (U8)flags;
    }
    if (mode == LC_DETAIL) {
        if (!flags)
            res[nr] = lzero(ldetail(ft));   /* no slot: the zero-size detail */
        return nr + 1;
    }
    return nr;
}

/* The number of values the call node n produces (without its detail). */
static U32 call_nvals(U32 n)
{
    U32 t = TY(n);
    return TKIND(t) == TY_TUPLE ? LIST_LEN(TYPE(t)->a) : t == TID_VOID ? 0 : 1;
}

/* err.detail.forward: `return f(...)` with identical detail types forwards
 * the detail (otherwise one side is NoDetail and the detail is zero). */
static int forwards_detail(U32 call)
{
    U32 ft = 0, mine = type_base(L.ftype);
    switch (KIND(call)) {
    case RK_CALL_DIRECT: ft = prog.funcs[REF(call)].type; break;
    case RK_CALL_VALUE: ft = type_base(TY(strip(ND(call).a))); break;
    default: return 0;
    }
    return TKIND(ft) == TY_FN && TYPE(type_base(ft))->c && TYPE(type_base(ft))->c == TYPE(mine)->c;
}

static U32 lbuiltin(U32 n, U32 *res)
{
    U32 args = ND(n).b, a0 = LLEN(args) > 0 ? LAT(args, 0) : 0, a1 = LLEN(args) > 1 ? LAT(args, 1) : 0;
    U32 t = TY(n), r, x, y;
    switch (REF(n)) {
    case BI_LEN: {
        U32 at = type_base(TY(a0));
        if (TKIND(at) == TY_PTR)
            at = type_base(TYPE(at)->a);
        if (TKIND(at) == TY_ARRAY) {
            /* (normally folded by the checker; reached when refolding) */
            r = kint(TID_I64, u64_to_ul(TYPE(at)->len));
            break;
        }
    }
        x = lx(a0);
        r = newreg(TID_I64);
        emit(IR_EXTRACT, TID_I64, r, x, REF_LEN, 0, 0);
        break;
    case BI_CAST:
        x = lx(a1);
        if (TY(a1) == t) {
            r = x;
            break;
        }
        r = newreg(t);
        emit(IR_CAST, t, r, x, 0, 0, site_at(SITE_CAST, n));
        break;
    case BI_TRUNCATE:
        x = lx(a1);
        r = newreg(t);
        emit(IR_TRUNC, t, r, x, 0, 0, 0);
        break;
    case BI_BITCAST:
        x = lx(a1);
        r = newreg(t);
        emit(IR_BITCAST, t, r, x, 0, 0, 0);
        break;
    case BI_TO_ANY:
        x = lx(a0);
        r = newreg(TID_ANY);
        emit(IR_MKANY, TID_ANY, r, x, IR_TID(TYPE(TY(a0))->a), 0, 0);
        break;
    case BI_FROM_ANY: {
        U32 tt0 = VAL_TYPE_OF(VALN(a0));
        x = lx(a1);
        emit(IR_CHKTID, 0, 0, x, IR_TID(tt0), 0, site_at(SITE_ANYTYPE, n));
        r = newreg(t);
        emit(IR_EXTRACT, t, r, x, 0, 0, 0);
        break;
    }
    case BI_ANY_IS: {
        U32 tt1 = VAL_TYPE_OF(VALN(a1));
        x = lx(a0);
        y = newreg(TID_U32);
        emit(IR_EXTRACT, TID_U32, y, x, ANY_TID, 0, 0);
        r = newreg(TID_BOOL);
        emit(IR_EQ, TID_U32, r, y, kint(TID_U32, (unsigned long)IR_TID(tt1)), 0, 0);
        break;
    }
    case BI_ANY_ID:
        x = lx(a0);
        r = newreg(TID_U32);
        emit(IR_EXTRACT, TID_U32, r, x, ANY_TID, 0, 0);
        break;
    case BI_ANY_TYPE_NAME: {
        U32 al;
        x = lx(a0);
        y = newreg(TID_U32);
        emit(IR_EXTRACT, TID_U32, y, x, ANY_TID, 0, 0);
        r = newreg(TID_STRING);
        al = mklist(&y, 1);
        emit(IR_INTRIN, 0, mklist(&r, 1), IN_TYPE_NAME, al, 0, 0);
        break;
    }
    case BI_UNWRAP: {
        U32 ot = TY(a0), ok;
        x = lx(a0);
        ok = is_some(x, ot);
        emit(IR_CHK, 0, 0, ok, 0, 0, site_at(SITE_UNWRAP, n));
        r = payload(x, ot);
        break;
    }
    case BI_MIN: case BI_MAX:
        x = lx(a0);
        y = lx(a1);
        r = newreg(t);
        emit(REF(n) == BI_MIN ? IR_MIN : IR_MAX, t, r, x, y, 0, 0);
        break;
    case BI_ABS:
        x = lx(a0);
        r = newreg(t);
        emit(IR_ABS, t, r, x, 0, 0, ir_class(t) == RC_INT ? site_at(SITE_OVERFLOW, n) : 0);
        break;
    case BI_ADD_CHECKED: case BI_SUB_CHECKED: case BI_MUL_CHECKED: {
        U32 et = TY(a0);
        x = lx(a0);
        y = lx(a1);
        res[0] = newreg(et);
        res[1] = newreg(TID_BOOL);
        emit(REF(n) == BI_ADD_CHECKED ? IR_ADDC : REF(n) == BI_SUB_CHECKED ? IR_SUBC : IR_MULC, et, res[0], x, y,
             res[1], 0);
        return 2;
    }
    case BI_TYPE_ID:
        if (irm.ct) {
            /* type ids are assigned after checking (spec 12.5, 13.2) */
            static const char msg[] = "type_id is not available during compile-time execution";
            U32 s = site_at(SITE_PANIC, n);
            irm.sites[s].fmt = ir_data_str(msg, (U32)sizeof msg - 1);
            irm.sites[s].fmt_len = (U32)sizeof msg - 1;
            emit(IR_TRAP, 0, 0, 0, 0, 0, s);
            setblock(newblock());   /* unreachable */
            r = kint(TID_U32, 0UL);
            break;
        }
        r = kint(TID_U32, (unsigned long)IR_TID(VAL_TYPE_OF(VALN(a0))));
        break;
    case BI_ERROR_NAME: case BI_ERROR_MESSAGE: {
        U32 al;
        x = lx(a0);
        r = newreg(TID_STRING);
        al = mklist(&x, 1);
        emit(IR_INTRIN, 0, mklist(&r, 1), REF(n) == BI_ERROR_NAME ? IN_ERROR_NAME : IN_ERROR_MESSAGE, al, 0, 0);
        break;
    }
    case BI_PANIC: {
        U32 s = site_at(SITE_PANIC, n), i, mark = L.nscr;
        Str m = L.f->strs[ND(a0).a];
        irm.sites[s].fmt = ir_data_str(m.p, m.len);
        irm.sites[s].fmt_len = m.len;
        for (i = 1; i < LLEN(args); i++)
            scr_push(lx(LAT(args, i)));
        emit(IR_TRAP, 0, 0, mklist(L.scr + mark, L.nscr - mark), 0, 0, s);
        L.nscr = mark;
        return 0;
    }
    case BI_OLD: {
        U32 i;
        for (i = 0; i < L.nold; i++)
            if (L.oldn[i] == n)
                break;
        if (i == L.nold)
            lfatal(n, "old() outside an ensures clause");
        r = L.oldr[i];
        break;
    }
    default:
        if (!VALN(n))
            lfatal(n, "builtin not supported at run time");
        r = lconst(t, VALN(n));
    }
    if (t == TID_VOID)
        return 0;
    res[0] = r;
    return 1;
}

/* ---- expressions ---- */

static U32 lx(U32 n)
{
    U32 v = VALN(n), t = TY(n);
    Node *nd = &ND(n);
    if (v && !(ir_lower_nofold && !VAL_IS_TYPE(v) && refold(n)))
        return lconst(t, v);
    switch (nd->kind) {
    case N_PAREN:
        return lx(nd->a);
    case N_RUN:
        return lx(nd->a);   /* evaluated by the checker (unless refolding) */
    case N_IDENT:
        return lident(n);
    case N_UNARY: {
        U32 a, r;
        if (nd->op == T_AMP) {
            Place p;
            lplace(nd->a, &p);
            return paddr(&p);
        }
        a = lx(nd->a);
        r = newreg(t);
        if (nd->op == T_BANG)
            emit(IR_LNOT, t, r, a, 0, 0, 0);
        else if (nd->op == T_MINUS)
            emit(IR_NEG, t, r, a, 0, 0, ir_class(t) == RC_INT ? site_op(SITE_OVERFLOW, n, T_MINUS) : 0);
        else
            emit(IR_NOT, t, r, a, 0, 0, 0);
        return r;
    }
    case N_BINARY: {
        U32 a, b;
        int op = nd->op;
        if (op == T_ANDAND || op == T_OROR)
            return lbool_via_branch(n);
        if (op == T_EQ || op == T_NE || op == T_LT || op == T_LE || op == T_GT || op == T_GE)
            return lcompare(n);
        a = lx(nd->a);
        b = lx(nd->b);
        return arith(op, t, a, b, n);
    }
    case N_CALL: {
        U32 res[64], k = lcall(n, res, LC_PLAIN);
        return k ? res[0] : 0;
    }
    case N_SELECT:
        return lselect(n);
    case N_INDEX:
        return lindex(n);
    case N_SLICE:
        return lslice(n);
    case N_DEREF: {
        Place p;
        lplace(n, &p);
        return pread(&p);
    }
    case N_LITERAL:
        return lliteral(n);
    default:
        lfatal(n, "unexpected expression");
        return 0;
    }
}

/* ---- scopes and defers ---- */

static void scope_open(void)
{
    GROW(L.scopes, L.capscopes, L.nscopes + 1, U32);
    L.scopes[L.nscopes++] = L.ndefers;
}

/* Emits the defers of scopes [level, nscopes) innermost first (does not
 * pop them). */
static void emit_defers(U32 level)
{
    U32 sc = L.nscopes, d;
    while (sc > level) {
        U32 base = L.scopes[sc - 1], top = sc == L.nscopes ? L.ndefers : L.scopes[sc];
        sc--;
        for (d = top; d > base; d--) {
            U32 saved = L.ndefers, node = L.defers[d - 1];
            if (ND(node).kind == N_ZONE)
                emit(IR_ZONE_END, 0, 0, 0, 0, 0, 0);    /* instr.zone.scope */
            else
                lstmt(ND(node).a);
            L.ndefers = saved;
        }
    }
}

static void scope_close(void)
{
    if (!is_term())
        emit_defers(L.nscopes - 1);
    L.ndefers = L.scopes[--L.nscopes];
}

/* ---- statements ---- */

static void lblock(U32 n)
{
    scope_open();
    lstmts(ND(n).a);
    scope_close();
}

static void lstmts(U32 list)
{
    U32 i;
    for (i = 0; i < LLEN(list); i++) {
        if (is_term())
            return;
        lstmt(LAT(list, i));
    }
}

static void ldefine(U32 n)
{
    U32 lhs = ND(n).a, rhs = ND(n).b, nl = LLEN(lhs), i, vals[64];
    if (nl > 64)
        lfatal(n, "too many variables");
    if (LLEN(rhs) == 1 && nl > 1) {
        U32 c = strip(LAT(rhs, 0));
        lcall(c, vals, nl == call_nvals(c) + 1 ? LC_DETAIL : LC_PLAIN);
    } else {
        for (i = 0; i < nl; i++) {
            U32 l = LAT(lhs, i), want = REF(l) ? prog.syms[REF(l)].type : TY(LAT(rhs, i));
            vals[i] = nl > 1 ? lx_copy(LAT(rhs, i)) : lxc(LAT(rhs, i), want);
            if (nl > 1 && CONV(LAT(rhs, i)) == CONV_WRAP)
                vals[i] = wrap(vals[i], TY(LAT(rhs, i)));
        }
    }
    for (i = 0; i < nl; i++) {
        U32 l = LAT(lhs, i), s = REF(l);
        if (!s || (prog.syms[s].flags & SF_BLANK))
            continue;
        if (KIND(l) == RK_DECLARE) {
            declare_var(s, vals[i]);
        } else {
            Place p;
            lplace(l, &p);
            pwrite(&p, vals[i]);
        }
    }
}

static int is_blank_node(U32 n)
{
    n = strip(n);
    return ND(n).kind == N_IDENT && L.f->toks[ND(n).tok].aux == L.blank;
}

static void lassign(U32 n)
{
    U32 lhs = ND(n).a, rhs = ND(n).b, nl = LLEN(lhs), i, vals[64];
    Place *ps;
    Place pbuf[8];
    if (nl > 64)
        lfatal(n, "too many places");
    ps = nl <= 8 ? pbuf : (Place *)xmalloc(nl * sizeof(Place));
    place_copy = nl > 1;
    for (i = 0; i < nl; i++) {
        U32 l = LAT(lhs, i);
        if (is_blank_node(l))
            ps[i].kind = -1;
        else
            lplace(l, &ps[i]);
    }
    place_copy = 0;
    if (LLEN(rhs) == 1 && nl > 1) {
        U32 c = strip(LAT(rhs, 0));
        lcall(c, vals, nl == call_nvals(c) + 1 ? LC_DETAIL : LC_PLAIN);
    } else {
        for (i = 0; i < nl; i++) {
            U32 r = LAT(rhs, i);
            vals[i] = nl > 1 ? lx_copy(r) : lx(r);
            if (CONV(r) == CONV_WRAP)
                vals[i] = wrap(vals[i], TY(r));
        }
    }
    for (i = 0; i < nl; i++)
        if (ps[i].kind >= 0)
            pwrite(&ps[i], vals[i]);
    if (ps != pbuf)
        free(ps);
}

static void lopassign(U32 n)
{
    static const int base_ops[] = {
        T_PLUS, T_MINUS, T_STAR, T_SLASH, T_PERCENT, T_PLUSPCT, T_MINUSPCT, T_STARPCT,
        T_AMP, T_PIPE, T_CARET, T_SHL, T_SHR
    };
    Place p;
    U32 cur, rhs, res;
    int op = base_ops[ND(n).op - T_PLUS_ASSIGN];
    lplace(ND(n).a, &p);
    cur = pread(&p);
    rhs = lx(ND(n).b);
    if (p.kind == PL_REG && cur == p.reg) {
        /* x op= e on a register variable: compute in place */
        U32 i0 = L.nins;
        res = arith(op, p.type, cur, rhs, n);
        if (L.nins == i0 + 1 && L.ins[i0].dst == res) {
            L.ins[i0].dst = p.reg;
            return;
        }
    } else {
        res = arith(op, p.type, cur, rhs, n);
    }
    pwrite(&p, res);
}

static void lvar(U32 n)
{
    U32 s = REF(n), t = prog.syms[s].type, v;
    if (!ND(n).c && sym_in_memory(s) && ir_zero_is_bytes(t)) {
        /* store the zero value directly (no aggregate register) */
        U32 off = box_alloc(t), ref = frameref(type_ptr(t), off);
        symloc_set(s, (U32)(off | BOXBIT));
        emit(IR_STORE, t, 0, ref, 0, 0, 0);
        return;
    }
    v = ND(n).c ? lxc(ND(n).c, t) : lzero(t);
    declare_var(s, v);
}

static U32 find_loop(U32 node)
{
    U32 i;
    for (i = L.nloops; i > 0; i--)
        if (L.loops[i - 1].node == node)
            return i - 1;
    lfatal(node, "break target not found");
    return 0;
}

static void push_loop(U32 node, U32 brk, U32 cont)
{
    GROW(L.loops, L.caploops, L.nloops + 1, LLoop);
    L.loops[L.nloops].node = node;
    L.loops[L.nloops].brk = brk;
    L.loops[L.nloops].cont = cont;
    L.loops[L.nloops].scope = L.nscopes;
    L.nloops++;
}

static void lif(U32 n)
{
    U32 c = ND(n).a, bt = newblock(), bf = newblock(), join = U32_MAX;
    if (ND(c).kind == N_COND_BIND) {
        U32 o = lx(ND(c).b), ot = TY(ND(c).b);
        emit(IR_BR, 0, 0, is_some(o, ot), bt, bf, 0);
        setblock(bt);
        bind(REF(c), payload(o, ot));
    } else {
        lbranch(c, bt, bf);
        setblock(bt);
    }
    lblock(ND(n).b);
    if (!is_term()) {
        join = newblock();
        emit(IR_JMP, 0, 0, join, 0, 0, 0);
    }
    setblock(bf);
    if (ND(n).c) {
        if (ND(ND(n).c).kind == N_IF)
            lif(ND(n).c);
        else
            lblock(ND(n).c);
    }
    if (!is_term()) {
        if (join == U32_MAX)
            join = newblock();
        emit(IR_JMP, 0, 0, join, 0, 0, 0);
    }
    if (join != U32_MAX)
        setblock(join);
}

static void lwhile(U32 n)
{
    U32 c = ND(n).a, bc = newblock(), bb = newblock(), bx = newblock();
    emit(IR_JMP, 0, 0, bc, 0, 0, 0);
    setblock(bc);
    if (ND(c).kind == N_COND_BIND) {
        U32 o = lx(ND(c).b), ot = TY(ND(c).b);
        emit(IR_BR, 0, 0, is_some(o, ot), bb, bx, 0);
        setblock(bb);
        bind(REF(c), payload(o, ot));
    } else {
        lbranch(c, bb, bx);
        setblock(bb);
    }
    push_loop(n, bx, bc);
    lblock(ND(n).b);
    L.nloops--;
    if (!is_term())
        emit(IR_JMP, 0, 0, bc, 0, 0, 0);
    setblock(bx);
}

static void lfor(U32 n)
{
    U32 rec = ND(n).a, t2 = XL(rec + 1), e = XL(rec + 2), hi = XL(rec + 3);
    U32 s1 = REF(n), bc = newblock(), bb = newblock(), bs = newblock(), bx = newblock();
    U32 idx, len, base = 0, val = 0, et = 0, step = 0, c;
    int kind = KIND(n), ref = (ND(n).flags & FOR_REF) != 0, nogen = 0, it = TID_I64;
    if (kind == RK_FOR_RANGE) {
        U32 lo = lx_copy(e), h = lx_copy(hi), xt = TY(e);
        idx = mov(xt, lo);
        emit(IR_JMP, 0, 0, bc, 0, 0, 0);
        setblock(bc);
        c = newreg(TID_BOOL);
        emit(IR_LT, xt, c, idx, h, 0, 0);
        emit(IR_BR, 0, 0, c, bb, bx, 0);
        setblock(bb);
        bind(s1, idx);
        push_loop(n, bx, bs);
        lblock(ND(n).b);
        L.nloops--;
        if (!is_term())
            emit(IR_JMP, 0, 0, bs, 0, 0, 0);
        setblock(bs);
        emit(IR_ADDW, xt, idx, idx, kint(xt, 1), 0, 0);
        emit(IR_JMP, 0, 0, bc, 0, 0, 0);
        setblock(bx);
        return;
    }
    (void)it;
    switch (kind) {
    case RK_FOR_SLICE: case RK_FOR_STRING:
        base = lx_copy(e);
        len = newreg(TID_I64);
        emit(IR_EXTRACT, TID_I64, len, base, REF_LEN, 0, 0);
        et = kind == RK_FOR_STRING ? TID_U8 : TYPE(type_base(TY(e)))->a;
        break;
    case RK_FOR_PTR_ARRAY: {
        U32 at = type_base(TYPE(type_base(TY(e)))->a);
        base = lx_copy(e);
        len = kint(TID_I64, (unsigned long)u64_to_ul(TYPE(at)->len));
        et = TYPE(at)->a;
        break;
    }
    default: { /* array */
        U32 at = type_base(TY(e));
        et = TYPE(at)->a;
        len = kint(TID_I64, (unsigned long)u64_to_ul(TYPE(at)->len));
        if (is_place(e)) {
            Place p;
            lplace(e, &p);
            nogen = p.nogen;
            base = paddr(&p);
        } else {
            val = lx_copy(e);
        }
    }
    }
    idx = mov(TID_I64, kint(TID_I64, 0));
    L.regvar[idx] = 2;
    emit(IR_JMP, 0, 0, bc, 0, 0, 0);
    setblock(bc);
    c = newreg(TID_BOOL);
    emit(IR_LT, TID_I64, c, idx, len, 0, 0);
    emit(IR_BR, 0, 0, c, bb, bx, 0);
    setblock(bb);
    if (kind == RK_FOR_STRING) {
        U32 rs[2], al;
        rs[0] = newreg(TID_RUNE);
        rs[1] = step = newreg(TID_I64);
        {
            U32 ar[2];
            ar[0] = base;
            ar[1] = idx;
            al = mklist(ar, 2);
        }
        emit(IR_INTRIN, 0, mklist(rs, 2), IN_UTF8_DECODE, al, 0, site_at(SITE_STALE, e));
        bind(s1, rs[0]);
    } else if (val) {
        U32 x = newreg(et);
        emit(IR_EXTRACTI, et, x, val, idx, 0, 0);
        bind(s1, x);
    } else {
        U32 r = newreg(type_ptr(et));
        emit(IR_REFIDX, type_ptr(et), r, base, idx, 0, 0);
        if (ref) {
            bind(s1, r);
        } else {
            U32 x = newreg(et);
            if (!nogen)
                emit(IR_CHKGEN, 0, 0, r, 0, 0, site_at(SITE_STALE, e));
            emit(IR_LOAD, et, x, r, 0, 0, 0);
            bind(s1, x);
        }
    }
    if (t2)
        bind(s1 + 1, idx);
    push_loop(n, bx, bs);
    lblock(ND(n).b);
    L.nloops--;
    if (!is_term())
        emit(IR_JMP, 0, 0, bs, 0, 0, 0);
    setblock(bs);
    emit(IR_ADDW, TID_I64, idx, idx, step ? step : kint(TID_I64, 1), 0, 0);
    emit(IR_JMP, 0, 0, bc, 0, 0, 0);
    setblock(bx);
}

static U32 case_const(U32 e)
{
    Val *x = VAL(VALN(e));
    if (x->kind == VK_ERROR)
        return kidx(u64_from_ul((unsigned long)error_id(x->u.r.a)));
    return kidx(x->u.i);
}

static void lswitch(U32 n)
{
    U32 subj = ND(n).a, clauses = ND(n).b, nc = LLEN(clauses), i, j, v, st = TY(subj), def = U32_MAX;
    U32 end = newblock(), mark = L.nscr, *cblk, cbuf[64], ut = 0, anyv = 0, uv = 0;
    int kind = KIND(n), reach_end = 0;
    cblk = nc <= 64 ? cbuf : (U32 *)xmalloc(nc * sizeof(U32));
    switch (kind) {
    case RK_SWITCH_VALUE:
        v = lx(subj);
        break;
    case RK_SWITCH_UNION: case RK_SWITCH_UNION_PTR: {
        U32 tagt;
        if (kind == RK_SWITCH_UNION_PTR) {
            U32 p = lx(subj);
            ut = TYPE(type_base(st))->a;
            emit(IR_CHKGEN, 0, 0, p, 0, 0, site_at(SITE_STALE, subj));
            uv = newreg(ut);
            emit(IR_LOAD, ut, uv, p, 0, 0, 0);
        } else {
            ut = st;
            uv = lx(subj);
        }
        tagt = TYPE(type_base(ut))->c;
        v = newreg(tagt);
        emit(IR_EXTRACT, tagt, v, uv, 0, 0, 0);
        break;
    }
    default: /* any */
        anyv = lx(subj);
        v = newreg(TID_U32);
        emit(IR_EXTRACT, TID_U32, v, anyv, ANY_TID, 0, 0);
        break;
    }
    for (i = 0; i < nc; i++) {
        U32 c = LAT(clauses, i), exprs = ND(c).a;
        cblk[i] = newblock();
        if (ND(c).flags & CASE_ELSE)
            def = cblk[i];
        for (j = 0; j < LLEN(exprs); j++) {
            U32 e = strip(LAT(exprs, j));
            if (kind == RK_SWITCH_VALUE) {
                scr_push(case_const(e));
            } else if (kind == RK_SWITCH_ANY) {
                U32 ty = VAL_TYPE_OF(VALN(e));
                scr_push(kidx(u64_from_ul((unsigned long)IR_TID(ty))));
            } else {
                U32 sel = ND(e).kind == N_CALL ? strip(ND(e).a) : e;
                scr_push(kidx(u64_from_ul((unsigned long)REF(sel))));
            }
            scr_push(cblk[i]);
        }
    }
    if (def == U32_MAX) {
        U32 save = L.cur;
        def = newblock();
        setblock(def);
        emit(IR_UNREACHABLE, 0, 0, 0, 0, 0, 0);
        setblock(save);
    }
    emit(IR_SWITCH, 0, 0, v, mklist(L.scr + mark, L.nscr - mark), def, 0);
    L.nscr = mark;
    for (i = 0; i < nc; i++) {
        U32 c = LAT(clauses, i), exprs = ND(c).a;
        setblock(cblk[i]);
        scope_open();
        if (LLEN(exprs) == 1 && kind != RK_SWITCH_VALUE) {
            U32 e = strip(LAT(exprs, 0));
            if (ND(e).kind == N_CALL) {
                U32 bn = LAT(ND(e).b, 0), s = REF(bn);
                if (kind == RK_SWITCH_ANY) {
                    U32 ty = VAL_TYPE_OF(VALN(e)), r = newreg(type_ptr(ty)), x = newreg(ty);
                    emit(IR_EXTRACT, type_ptr(ty), r, anyv, 0, 0, 0);
                    emit(IR_CHKGEN, 0, 0, r, 0, 0, site_at(SITE_STALE, e));
                    emit(IR_LOAD, ty, x, r, 0, 0, 0);
                    bind(s, x);
                } else {
                    U32 sel = strip(ND(e).a), pt = field_type(ut, REF(sel)), x = newreg(pt);
                    emit(IR_EXTRACT, pt, x, uv, ir_union_payload_off(ut), 0, 0);
                    bind(s, x);
                }
            }
        }
        lstmts(ND(c).b);
        scope_close();
        if (!is_term()) {
            emit(IR_JMP, 0, 0, end, 0, 0, 0);
            reach_end = 1;
        }
    }
    if (cblk != cbuf)
        free(cblk);
    setblock(end);
    if (!reach_end)
        emit(IR_UNREACHABLE, 0, 0, 0, 0, 0, 0);
}

static void ljump(U32 n)
{
    U32 li = find_loop(REF(n));
    emit_defers(L.loops[li].scope);
    emit(IR_JMP, 0, 0, ND(n).kind == N_BREAK ? L.loops[li].brk : L.loops[li].cont, 0, 0, 0);
}

static int fn_last_error(void)
{
    U32 rl = TYPE(L.ftype)->b;
    return LIST_LEN(rl) > 0 && LIST_AT(rl, LIST_LEN(rl) - 1) == TID_ERROR;
}

static void goto_epilogue(void)
{
    if (L.epi == U32_MAX)
        L.epi = newblock();
    emit(IR_JMP, 0, 0, L.epi, 0, 0, 0);
}

static void lreturn(U32 n)
{
    U32 exprs = ND(n).a, ne = LLEN(exprs), i, vals[64];
    int blank = 0;
    if (ne == 1 && ND(strip(LAT(exprs, 0))).kind == N_CALL && fn_last_error() &&
        (L.nres > 1 || CONV(LAT(exprs, 0)) == CONV_NONE) && forwards_detail(strip(LAT(exprs, 0)))) {
        lcall(strip(LAT(exprs, 0)), vals, LC_FORWARD);
    } else if (ne == 1 && L.nres > 1) {
        lcall(strip(LAT(exprs, 0)), vals, LC_PLAIN);
    } else {
        for (i = 0; i < ne && i < L.nres; i++) {
            U32 e = LAT(exprs, i);
            if (CONV(e) == CONV_POISON)
                blank = 1;
            vals[i] = lxc(e, LIST_AT(TYPE(L.ftype)->b, i));
        }
    }
    if (blank) {
        U32 ok = newreg(TID_BOOL), s = site_at(SITE_PLACEHOLDER, n);
        emit(IR_NE, TID_ERROR, ok, vals[L.nres - 1], kint(TID_ERROR, 0), 0, 0);
        emit(IR_CHK, 0, 0, ok, 0, 0, s);
    }
    if (ne == L.nres + 1) {
        /* err.detail.eval: the detail operand, only when the error is not ok */
        U32 c = newreg(TID_BOOL), bd = newblock(), bj = newblock(), d = ldetail(L.ftype), v;
        emit(IR_NE, TID_ERROR, c, vals[L.nres - 1], kint(TID_ERROR, 0), 0, 0);
        emit(IR_BR, 0, 0, c, bd, bj, 0);
        setblock(bd);
        v = lxc(LAT(exprs, L.nres), d);
        if (has_slot(L.ftype))
            emit(IR_DSTORE, d, 0, v, 0, 0, 0);
        emit(IR_JMP, 0, 0, bj, 0, 0, 0);
        setblock(bj);
    }
    for (i = 0; i < L.nres; i++)
        emit(IR_MOV, L.regt[L.res[i]], L.res[i], vals[i], 0, 0, 0);
    emit_defers(0);
    goto_epilogue();
}

static void lassert(U32 n)
{
    int audit = (ND(n).flags & ASSERT_AUDIT) != 0;
    U32 s;
    if (audit && !irm.audits)
        return;
    s = mksite(audit ? SITE_AUDIT : SITE_ASSERT, L.f->toks[ND(n).tok].off);
    cond_text(s, ND(n).a);
    if (!ND(n).b) {
        emit(IR_CHK, 0, 0, lx(ND(n).a), 0, 0, s);
    } else {
        U32 ok = newblock(), fail = newblock(), args = ND(n).c, i, mark = L.nscr;
        Str m = L.f->strs[ND(ND(n).b).a];
        irm.sites[s].fmt = ir_data_str(m.p, m.len);
        irm.sites[s].fmt_len = m.len;
        lbranch(ND(n).a, ok, fail);
        setblock(fail);
        for (i = 0; i < LLEN(args); i++)
            scr_push(lx(LAT(args, i)));
        emit(IR_TRAP, 0, 0, mklist(L.scr + mark, L.nscr - mark), 0, 0, s);
        L.nscr = mark;
        setblock(ok);
    }
}

/* The comptime-known name of a #zone / #count (instr.zone.name). */
static U32 instr_name(U32 e, U32 *len)
{
    Str s = vt.strs[VAL(VALN(e))->u.r.a];
    *len = s.len;
    return ir_data_str(s.p, s.len);
}

/* #zone N B: zone_begin, then B with a zone_end registered first among
 * B's defers, so it runs on every exit after them (instr.zone.scope).
 * Without instrumentation exactly the block B (instr.off.nothing). */
static void lzone(U32 n)
{
    U32 b = ND(n).b, a, len;
    if (!instr_opts.enabled) {
        lblock(b);
        return;
    }
    a = instr_name(ND(n).a, &len);
    emit(IR_ZONE_BEGIN, 0, 0, a, len, 0, 0);
    scope_open();
    GROW(L.defers, L.capdefers, L.ndefers + 1, U32);
    L.defers[L.ndefers++] = n;
    lstmts(ND(b).a);
    scope_close();
}

/* #count N[, v]: nothing (v not evaluated) unless instrumentation is on. */
static void lcount(U32 n)
{
    U32 a, len, v = 0;
    if (!instr_opts.enabled)
        return;
    a = instr_name(ND(n).a, &len);
    if (ND(n).b)
        v = lxc(ND(n).b, TID_I64);
    emit(IR_COUNT, 0, 0, a, len, v, 0);
}

static void lstmt(U32 n)
{
    switch (ND(n).kind) {
    case N_BLOCK:
        lblock(n);
        break;
    case N_UNSAFE:
        lblock(ND(n).a);
        break;
    case N_EXPR_STMT: {
        U32 res[64];
        lcall(strip(ND(n).a), res, LC_PLAIN);
        break;
    }
    case N_DEFINE:
        ldefine(n);
        break;
    case N_ASSIGN:
        lassign(n);
        break;
    case N_OP_ASSIGN:
        lopassign(n);
        break;
    case N_VAR:
        lvar(n);
        break;
    case N_CONST:
        break;
    case N_IF:
        lif(n);
        break;
    case N_WHILE:
        lwhile(n);
        break;
    case N_FOR:
        lfor(n);
        break;
    case N_SWITCH:
        lswitch(n);
        break;
    case N_RETURN:
        lreturn(n);
        break;
    case N_BREAK: case N_CONTINUE:
        ljump(n);
        break;
    case N_DEFER:
        GROW(L.defers, L.capdefers, L.ndefers + 1, U32);
        L.defers[L.ndefers++] = n;
        break;
    case N_ASSERT:
        lassert(n);
        break;
    case N_ZONE:
        lzone(n);
        break;
    case N_COUNTER:
        lcount(n);
        break;
    default:
        lfatal(n, "unexpected statement");
    }
}

/* ---- old() ---- */

static void find_olds(U32 n)
{
    Node *nd;
    U32 i;
    if (!n)
        return;
    nd = &ND(n);
    switch (nd->kind) {
    case N_CALL:
        if (KIND(n) == RK_CALL_BUILTIN && REF(n) == BI_OLD) {
            U32 r = lx_copy(LAT(nd->b, 0));
            GROW(L.oldn, L.capold, L.nold + 1, U32);
            GROW(L.oldr, L.capold2, L.nold + 1, U32);
            L.oldn[L.nold] = n;
            L.oldr[L.nold] = r;
            L.nold++;
            return;
        }
        find_olds(nd->a);
        for (i = 0; i < LLEN(nd->b); i++)
            find_olds(LAT(nd->b, i));
        return;
    case N_BINARY: case N_INDEX:
        find_olds(nd->a);
        find_olds(nd->b);
        return;
    case N_SLICE:
        find_olds(nd->a);
        find_olds(nd->b);
        find_olds(nd->c);
        return;
    case N_UNARY: case N_PAREN: case N_SELECT: case N_DEREF: case N_SPREAD:
        find_olds(nd->a);
        return;
    case N_LITERAL:
        for (i = 0; i < LLEN(nd->b); i++)
            find_olds(LAT(nd->b, i));
        return;
    case N_FIELD_INIT:
        find_olds(nd->b);
        return;
    default:
        return;
    }
}

/* ---- functions ---- */

static void begin_func(U32 irf, U32 func, U32 file, U32 ann)
{
    AnnSet *a = &prog.anns[ann];
    L.irf = irf;
    L.func = func;
    L.file = file;
    L.f = prog.files[file];
    L.alo = a->lo;
    L.at = a->type;
    L.av = a->val;
    L.ar = a->ref;
    L.ak = a->kind;
    L.ac = a->conv;
    L.nodes = L.f->ast.nodes;
    L.nins = 0;
    L.nblocks = 0;
    L.nregs = 0;
    L.box = 0;
    L.ndefers = L.nscopes = L.nloops = 0;
    L.nold = 0;
    L.nscr = 0;
    L.nres = 0;
    nrst = 0;
    L.epi = U32_MAX;
    L.has_ensures = 0;
    kc_serial++;
    kc_count = 0;
    setblock(newblock());   /* b0: prologue (frame, constants) */
    L.frame_ins = emit(IR_FRAME_ENTER, 0, 0, 0, 0, 0, 0);
    setblock(newblock());
}

/* The block that a jump to b really reaches, skipping blocks that contain
 * only a jump (and NOPs). */
static U32 jump_target(U32 b)
{
    U32 hops = 0;
    for (;;) {
        U32 k = L.blocks[b].head;
        while (k != U32_MAX && L.ins[k].op == IR_NOP)
            k = L.next[k];
        if (k == U32_MAX || L.ins[k].op != IR_JMP || L.ins[k].a == b || ++hops > 64)
            return b;
        b = L.ins[k].a;
    }
}

/* Jump threading: retargets every jump past jump-only blocks (which then
 * become unreachable); a branch with equal targets becomes a jump. */
static void thread_jumps(U32 *tmp)
{
    U32 b;
    for (b = 0; b < L.nblocks; b++)
        tmp[b] = jump_target(b);
    for (b = 0; b < L.nblocks; b++) {
        IrIns *t = &L.ins[L.blocks[b].tail];
        if (t->op == IR_JMP) {
            U32 k;
            t->a = tmp[t->a];
            /* a jump to a block that only returns: return directly */
            k = L.blocks[t->a].head;
            while (k != U32_MAX && L.ins[k].op == IR_NOP)
                k = L.next[k];
            if (k != U32_MAX && L.ins[k].op == IR_RET)
                *t = L.ins[k];
        } else if (t->op == IR_BR) {
            t->b = tmp[t->b];
            t->c = tmp[t->c];
            if (t->b == t->c) {
                t->op = IR_JMP;
                t->a = t->b;
                t->b = t->c = 0;
            }
        } else if (t->op == IR_SWITCH) {
            U32 l = t->b, q;
            for (q = 0; l && q < IR_LIST_LEN(l); q += 2)
                irm.lists[l + 1 + q + 1] = tmp[irm.lists[l + 1 + q + 1]];
            t->c = tmp[t->c];
        }
    }
}

/* Appends a block to its predecessor when it is the target of that
 * predecessor's jump and has no other predecessor. */
static void merge_blocks(U32 *preds)
{
    U32 b, k;
    memset(preds, 0, L.nblocks * sizeof(U32));
    preds[0] = 2;   /* the entry block is never merged away */
    for (b = 0; b < L.nblocks; b++) {
        IrIns *t = &L.ins[L.blocks[b].tail];
        if (t->op == IR_JMP) {
            preds[t->a]++;
        } else if (t->op == IR_BR) {
            preds[t->b]++;
            preds[t->c]++;
        } else if (t->op == IR_SWITCH) {
            U32 l = t->b, q;
            for (q = 0; l && q < IR_LIST_LEN(l); q += 2)
                preds[irm.lists[l + 1 + q + 1]]++;
            preds[t->c]++;
        }
    }
    for (b = 0; b < L.nblocks; b++) {
        for (;;) {
            IrIns *t;
            U32 c;
            if (L.blocks[b].tail == U32_MAX)
                break;
            t = &L.ins[L.blocks[b].tail];
            if (t->op != IR_JMP)
                break;
            c = t->a;
            if (c == b || preds[c] != 1 || L.blocks[c].head == U32_MAX)
                break;
            t->op = IR_NOP;
            L.next[L.blocks[b].tail] = L.blocks[c].head;
            L.blocks[b].tail = L.blocks[c].tail;
            /* c becomes an unreachable empty block */
            L.blocks[c].head = L.blocks[c].tail = U32_MAX;
            preds[c] = 0;
        }
    }
    (void)k;
}

/* Copies the builder into irm: reachable blocks only, NOPs dropped. */
static void finish_func(void)
{
    IrFunc *fn = &irm.funcs[L.irf];
    U32 *map = 0, *stack, nstack = 0, b, i, nb = 0;
    int frame = L.box > 0;
    L.cur = 0;
    emit(IR_JMP, 0, 0, 1, 0, 0, 0);     /* end of the prologue */
    /* frame instructions */
    for (i = 0; i < L.nins; i++)
        if (!frame && (L.ins[i].op == IR_FRAME_ENTER || L.ins[i].op == IR_FRAME_EXIT))
            L.ins[i].op = IR_NOP;
    if (frame)
        L.ins[L.frame_ins].a = (L.box + 15) / 16 * 16;
    for (b = 0; b < L.nblocks; b++)
        if (!L.blocks[b].term) {
            setblock(b);
            emit(IR_UNREACHABLE, 0, 0, 0, 0, 0, 0);
        }
    map = (U32 *)xmalloc((L.nblocks + 1) * 2 * sizeof(U32));
    stack = map + L.nblocks + 1;
    thread_jumps(map);
    merge_blocks(map);
    for (b = 0; b < L.nblocks; b++)
        map[b] = U32_MAX;
    map[0] = 0;
    stack[nstack++] = 0;
    while (nstack) {
        U32 bb = stack[--nstack];
        IrIns *t = &L.ins[L.blocks[bb].tail];
        U32 targets[3], nt = 0, k;
        if (t->op == IR_JMP) {
            targets[nt++] = t->a;
        } else if (t->op == IR_BR) {
            targets[nt++] = t->b;
            targets[nt++] = t->c;
        } else if (t->op == IR_SWITCH) {
            U32 l = t->b;
            for (k = 0; l && k < IR_LIST_LEN(l); k += 2) {
                U32 tb = IR_LIST_AT(l, k + 1);
                if (map[tb] == U32_MAX) {
                    map[tb] = 0;
                    stack[nstack++] = tb;
                }
            }
            targets[nt++] = t->c;
        }
        for (k = 0; k < nt; k++)
            if (map[targets[k]] == U32_MAX) {
                map[targets[k]] = 0;
                stack[nstack++] = targets[k];
            }
    }
    /* number reachable blocks in creation order */
    for (b = 0; b < L.nblocks; b++)
        if (map[b] != U32_MAX)
            map[b] = nb++;
    fn->block0 = irm.nblocks;
    fn->nblocks = nb;
    GROW(irm.blocks, irm.capblocks, irm.nblocks + nb, IrBlock);
    for (b = 0; b < L.nblocks; b++) {
        U32 k;
        IrBlock *ob;
        if (map[b] == U32_MAX)
            continue;
        ob = &irm.blocks[irm.nblocks++];
        ob->first = irm.nins;
        ob->n = 0;
        for (k = L.blocks[b].head; k != U32_MAX; k = L.next[k]) {
            IrIns *in = &L.ins[k];
            if (in->op == IR_NOP)
                continue;
            GROW(irm.ins, irm.capins, irm.nins + 1, IrIns);
            irm.ins[irm.nins] = *in;
            in = &irm.ins[irm.nins];
            if (in->op == IR_JMP)
                in->a = map[in->a];
            else if (in->op == IR_BR) {
                in->b = map[in->b];
                in->c = map[in->c];
            } else if (in->op == IR_SWITCH) {
                U32 l = in->b, q;
                for (q = 0; l && q < IR_LIST_LEN(l); q += 2)
                    irm.lists[l + 1 + q + 1] = map[irm.lists[l + 1 + q + 1]];
                in->c = map[in->c];
            }
            irm.nins++;
            ob->n++;
            if (op_is_term(in->op))
                break;
        }
    }
    free(map);
    fn = &irm.funcs[L.irf];
    fn->reg0 = irm.nregs;
    fn->nregs = L.nregs;
    GROW(irm.regs, irm.capregs, irm.nregs + L.nregs + 1, U32);
    memcpy(irm.regs + irm.nregs, L.regt + 1, L.nregs * sizeof(U32));
    irm.nregs += L.nregs;
    fn->box_size = frame ? (L.box + 15) / 16 * 16 : 0;
    if (frame)
        fn->flags |= IRF_FRAME;
    fn->flags |= IRF_LOWERED;
    for (i = 0; i < L.ntouched; i++)
        L.symloc[L.touched[i]] = 0;
    L.ntouched = 0;
}

static void epilogue(void)
{
    U32 i, cl, nb;
    if (L.epi == U32_MAX)
        return;
    setblock(L.epi);
    if (L.has_ensures) {
        U32 ok = U32_MAX, saved;
        if (fn_last_error()) {
            U32 c = newreg(TID_BOOL), go = newblock();
            ok = newblock();
            emit(IR_EQ, TID_ERROR, c, L.res[L.nres - 1], kint(TID_ERROR, 0), 0, 0);
            emit(IR_BR, 0, 0, c, go, ok, 0);
            setblock(go);
        }
        cl = XL(ND(L.fnode).c);
        for (i = 0; i < LLEN(cl); i++) {
            U32 c = LAT(cl, i), s;
            if (!(ND(c).flags & CONTRACT_ENSURES))
                continue;
            if ((ND(c).flags & CONTRACT_AUDIT) && !irm.audits)
                continue;
            s = site_at(SITE_ENSURES, ND(c).a);
            cond_text(s, ND(c).a);
            emit(IR_CHK, 0, 0, lx(ND(c).a), 0, 0, s);
        }
        if (ok != U32_MAX) {
            emit(IR_JMP, 0, 0, ok, 0, 0, 0);
            setblock(ok);
        }
        saved = 0;
        (void)saved;
    }
    emit(IR_FRAME_EXIT, 0, 0, 0, 0, 0, 0);
    nb = mklist(L.res, L.nres);
    emit(IR_RET, 0, 0, nb, 0, 0, 0);
}

static void lower_body(U32 irf, U32 func)
{
    Func *fu = &prog.funcs[func];
    U32 n = fu->node, body, i;
    begin_func(irf, func, fu->file, fu->ann);
    L.fnode = n;
    L.ftype = fu->type;
    if (ND(n).kind == N_TEST) {
        U32 p = ND(n).b;
        body = ND(n).c;
        if (p) {
            U32 r = newreg(LIST_AT(TYPE(fu->type)->a, 0));
            bind(REF(p), r);
            irm.funcs[irf].nparams = 1;
        }
    } else {
        U32 params = ND(n).a, pl = TYPE(fu->type)->a, cl = XL(ND(n).c), rl = TYPE(fu->type)->b, np = 0;
        body = XL(ND(n).c + 1);
        for (i = 0; i < LLEN(params); i++) {
            U32 p = LAT(params, i), pt, r;
            if (KIND(p) == RK_CTPARAM)
                continue;   /* compile-time parameter of an instantiation */
            pt = LIST_AT(pl, np++);
            if (ND(p).flags & PARAM_VARIADIC)
                pt = type_slice(pt);
            r = newreg(pt);
            bind(REF(p), r);
        }
        irm.funcs[irf].nparams = np;
        L.nres = LIST_LEN(rl);
        if (L.nres > 64)
            lfatal(n, "too many results");
        for (i = 0; i < L.nres; i++)
            L.res[i] = newreg(LIST_AT(rl, i));
        /* requires: blame the caller (spec 9.5) */
        for (i = 0; i < LLEN(cl); i++) {
            U32 c = LAT(cl, i), s;
            if (ND(c).flags & CONTRACT_ENSURES) {
                L.has_ensures = 1;
                continue;
            }
            if ((ND(c).flags & CONTRACT_AUDIT) && !irm.audits)
                continue;
            s = site_at(SITE_REQUIRES, ND(c).a);
            cond_text(s, ND(c).a);
            emit(IR_CHK, 0, 0, lx(ND(c).a), 0, 0, s);
        }
        /* old(e): evaluated on entry, after the requires clauses */
        for (i = 0; i < LLEN(cl); i++) {
            U32 c = LAT(cl, i);
            if ((ND(c).flags & CONTRACT_ENSURES) && (!(ND(c).flags & CONTRACT_AUDIT) || irm.audits))
                find_olds(ND(c).a);
        }
    }
    scope_open();
    lstmts(ND(body).a);
    if (!is_term()) {
        emit_defers(0);
        if (L.nres == 0)
            goto_epilogue();
        else
            emit(IR_UNREACHABLE, 0, 0, 0, 0, 0, 0);
    }
    L.ndefers = L.scopes[--L.nscopes];
    epilogue();
    finish_func();
}

static void intrin_setup(void)
{
    static const char *const raw_names[] = {
        "offset", "diff", "load", "store", "copy", "fill", "init_header", "header_gen", "header_flags",
        "header_size", "bump_gen", "make_ptr", "make_slice", "make_string", "block_of", "slice_block",
        "string_block"
    };
    U32 m, i;
    if (L.ready)
        return;
    L.ready = 1;
    L.raw_mod = L.fmt_mod = U32_MAX;
    for (m = 0; m < prog.nmods; m++) {
        if (strcmp(prog.mods[m].path, "std/raw") == 0)
            L.raw_mod = m;
        if (strcmp(prog.mods[m].path, "std/fmt") == 0)
            L.fmt_mod = m;
    }
    for (i = 0; i < sizeof raw_names / sizeof raw_names[0]; i++)
        L.in_names[IN_RAW_OFFSET + i] = intern_cstr(&prog.ctx.names, raw_names[i]);
    L.in_names[IN_FMT_F64] = intern_cstr(&prog.ctx.names, "fmt_f64");
    L.blank = intern_cstr(&prog.ctx.names, "_");
}

int ir_intrin_of_sym(U32 s)
{
    Sym *sy;
    U32 i;
    intrin_setup();
    if (!s)
        return 0;
    sy = &prog.syms[s];
    if (!(sy->flags & SF_GLOBAL))
        return 0;
    if (sy->module == L.raw_mod) {
        for (i = IN_RAW_OFFSET; i <= IN_RAW_STRING_BLOCK; i++)
            if (L.in_names[i] == sy->name)
                return (int)i;
    } else if (sy->module == L.fmt_mod && sy->name == L.in_names[IN_FMT_F64]) {
        return IN_FMT_F64;
    }
    return 0;
}

int ir_intrin_of_func(U32 func)
{
    return ir_intrin_of_sym(prog.funcs[func].sym);
}

int ir_lower(U32 f, U32 *need)
{
    IrFunc *fn = &irm.funcs[f];
    U32 func = fn->func;
    if (fn->flags & IRF_LOWERED)
        return 1;
    intrin_setup();
    if (!func || !(prog.funcs[func].flags & FN_F_CHECKED)) {
        if (need)
            *need = func;
        return 0;
    }
    lower_body(f, func);
    return 1;
}

U32 ir_thunk(U32 file, U32 ann, U32 node, U32 type)
{
    U32 f = ir_new_func(0, 0, "thunk", 5), r;
    intrin_setup();
    irm.funcs[f].flags |= IRF_THUNK;
    irm.funcs[f].nres = 1;
    begin_func(f, 0, file, ann);
    L.fnode = node;
    L.nres = 1;
    r = lxc(node, type);
    L.res[0] = r;
    emit(IR_FRAME_EXIT, 0, 0, 0, 0, 0, 0);
    emit(IR_RET, 0, 0, mklist(&r, 1), 0, 0, 0);
    finish_func();
    return f;
}

U32 ir_clause_thunk(U32 func, U32 clause, const U32 *args, U32 varlen)
{
    Func *fu = &prog.funcs[func];
    U32 f = ir_new_func(0, 0, "requires", 8), r, params, pl, i, np = 0;
    intrin_setup();
    irm.funcs[f].flags |= IRF_THUNK;
    irm.funcs[f].nres = 1;
    begin_func(f, func, fu->file, fu->ann);
    L.fnode = fu->node;
    L.ftype = fu->type;
    L.nres = 1;
    params = ND(fu->node).a;
    pl = TYPE(fu->type)->a;
    for (i = 0; i < LLEN(params); i++) {
        U32 p = LAT(params, i), pt;
        if (KIND(p) == RK_CTPARAM)
            continue;
        pt = LIST_AT(pl, np);
        if (ND(p).flags & PARAM_VARIADIC) {
            if (varlen != U32_MAX) {
                /* a slice of varlen zero elements (only its length is used) */
                U32 st = type_slice(pt), s = newreg(st);
                if (varlen == 0) {
                    s = lzero(st);
                } else {
                    U32 at = type_array(pt, u64_from_ul((unsigned long)varlen)), off = box_alloc(at);
                    U32 ref = frameref(type_ptr(at), off);
                    emit(IR_SUBSLICE, st, s, ref, kint(TID_I64, 0), kint(TID_I64, (unsigned long)varlen), 0);
                }
                bind(REF(p), s);
            }
        } else if (args[np]) {
            bind(REF(p), lconst(pt, args[np]));
        }
        np++;
    }
    r = lx(ND(clause).a);
    L.res[0] = r;
    emit(IR_FRAME_EXIT, 0, 0, 0, 0, 0, 0);
    emit(IR_RET, 0, 0, mklist(&r, 1), 0, 0, 0);
    finish_func();
    return f;
}

void ir_lower_all(int all_modules)
{
    U32 i;
    for (i = 1; i < prog.nfuncs; i++) {
        Func *fu = &prog.funcs[i];
        if (!all_modules && fu->module != 0)
            continue;
        if (!(fu->flags & FN_F_CHECKED))
            continue;
        ir_lower(ir_func_of(i), 0);
    }
}

void ir_dump(Buf *out, int all_modules)
{
    U32 i;
    ir_lower_all(all_modules);
    for (i = 1; i < prog.nfuncs; i++) {
        Func *fu = &prog.funcs[i];
        if (!all_modules && fu->module != 0)
            continue;
        if (!(fu->flags & FN_F_CHECKED))
            continue;
        ir_dump_func(out, ir_func_of(i));
    }
}
